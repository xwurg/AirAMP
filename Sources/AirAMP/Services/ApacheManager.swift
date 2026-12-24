import Foundation

enum ApacheManagerError: LocalizedError {
    case httpdNotFound
    case configSyntaxError(String)
    case portInUse(Int)
    case privilegedPortUnsupported(Int)
    case startupFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpdNotFound:
            return "macOS Apache (/usr/sbin/httpd) was not found."
        case .configSyntaxError(let details):
            return "Apache configuration syntax error:\n\(details)"
        case .portInUse(let port):
            return "Port \(port) is already in use by another application."
        case .privilegedPortUnsupported(let port):
            return "Port \(port) requires root privileges. Please use a port ≥ 1024 (such as 8888 or 8080)."
        case .startupFailed(let details):
            return "Failed to start web server: \(details)"
        }
    }
}

struct PHPBackendAssignment: Sendable {
    enum Mode: Sendable {
        case fpmSocket(String)           // Unix socket path
        case cliProxyPort(Int, String)   // Loopback port + docRoot
    }
    let version: InstalledPHPVersion
    let mode: Mode
}

final class ApacheManager: @unchecked Sendable {
    let layout: DirectoryLayout
    let phpManager: PHPManager

    private let lock = NSLock()
    private var httpdProcess: Process?
    private var fpmProcesses: [String: Process] = [:]
    private var cliServerProcesses: [Process] = []
    private var activeSockets: [String] = []
    private var lastGeneratedCertDomains: Set<String> = []

    static let systemHttpdBinary = "/usr/sbin/httpd"
    static let modulesDir = "/usr/libexec/apache2"

    /// Resolves the Apache binary to run.
    /// Strongly prefers AirAMP's bundled self-contained Apache 2.4 (`airamp-httpd`),
    /// which legitimately inherits AirAMP.app's macOS TCC folder permissions (Desktop,
    /// Documents, Downloads, External Drives). Apple's `/usr/sbin/httpd` carries the
    /// `com.apple.private.responsibility.set-to-self.at-launch` entitlement, which
    /// detaches it from GUI app TCC grants and causes 403 Forbidden on Desktop/Documents.
    static func resolveHttpdBinary() -> (path: String, isStaticBundled: Bool) {
        let fm = FileManager.default
        if let macOSDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let bundled = macOSDir.appendingPathComponent("airamp-httpd").path
            if fm.isExecutableFile(atPath: bundled) {
                return (bundled, true)
            }
        }
        if let resourceDir = Bundle.main.resourceURL {
            let bundled = resourceDir.appendingPathComponent("airamp-httpd").path
            if fm.isExecutableFile(atPath: bundled) {
                return (bundled, true)
            }
        }
        return (systemHttpdBinary, false)
    }

    static var httpdBinary: String {
        resolveHttpdBinary().path
    }

    init(layout: DirectoryLayout, phpManager: PHPManager) {
        self.layout = layout
        self.phpManager = phpManager
    }

    var isRunning: Bool {
        lock.lock()
        let procRunning = httpdProcess?.isRunning ?? false
        lock.unlock()
        if procRunning { return true }
        if let pid = ProcessRunner.readPID(from: layout.httpdPidFile) {
            return ProcessRunner.isProcessRunning(pid: pid)
        }
        return false
    }

    // MARK: - Start / Stop

    func start(config: AppConfig, installedPHPs: [InstalledPHPVersion]) async throws {
        let resolvedHttpd = Self.resolveHttpdBinary()
        guard FileManager.default.isExecutableFile(atPath: resolvedHttpd.path) else {
            throw ApacheManagerError.httpdNotFound
        }

        try layout.scaffoldDefaultFiles(config: config)

        // Ensure stale processes from previous runs are cleaned up
        await stop()

        // Validate ports
        let allListenPorts = Self.collectListenPorts(config: config)
        for port in allListenPorts {
            if port < 1024 && geteuid() != 0 {
                throw ApacheManagerError.privilegedPortUnsupported(port)
            }
            if ProcessRunner.isPortInUse(port) {
                throw ApacheManagerError.portInUse(port)
            }
        }

        // Generate SSL certs if SSL is enabled
        var sslReady = false
        if config.enableSSL {
            do {
                try await ensureSSLCertificate(config: config)
                sslReady = FileManager.default.fileExists(atPath: layout.sslCertFile.path)
                    && FileManager.default.fileExists(atPath: layout.sslKeyFile.path)
            } catch {
                layout.appendAppLog("SSL certificate generation skipped: \(error.localizedDescription)")
                sslReady = false
            }
        }

        // Resolve PHP version for default host + each enabled vhost
        let phpByID = Dictionary(uniqueKeysWithValues: installedPHPs.map { ($0.id, $0) })
        let defaultPHP = config.activePHPVersionID.flatMap { phpByID[$0] } ?? installedPHPs.first

        var neededFPMVersions: [String: InstalledPHPVersion] = [:]
        var cliFallbackPorts: [String: Int] = [:] // key: "default" or vhost.id.uuidString
        var nextCLIServerPort = 19100

        if let defaultPHP {
            if defaultPHP.hasFPM {
                neededFPMVersions[defaultPHP.id] = defaultPHP
            } else if defaultPHP.hasCLI {
                cliFallbackPorts["default"] = nextCLIServerPort
                nextCLIServerPort += 1
            }
        }

        for host in config.virtualHosts where host.isEnabled {
            let resolved = host.phpVersionID.flatMap { phpByID[$0] } ?? defaultPHP
            guard let resolved else { continue }
            if resolved.hasFPM {
                neededFPMVersions[resolved.id] = resolved
            } else if resolved.hasCLI {
                cliFallbackPorts[host.id.uuidString] = nextCLIServerPort
                nextCLIServerPort += 1
            }
        }

        // 1. Start PHP-FPM pools
        var socketByVersionID: [String: String] = [:]
        for (versionID, version) in neededFPMVersions {
            let socketPath = try startPHPFPM(for: version)
            socketByVersionID[versionID] = socketPath
        }

        // 2. Start CLI-only fallback workers if any PHP version lacks php-fpm
        if let defaultPHP, let port = cliFallbackPorts["default"] {
            try startCLIFallbackServer(for: defaultPHP, docRoot: config.documentRoot, port: port)
        }
        for host in config.virtualHosts where host.isEnabled {
            if let port = cliFallbackPorts[host.id.uuidString],
               let resolved = (host.phpVersionID.flatMap { phpByID[$0] } ?? defaultPHP) {
                try startCLIFallbackServer(for: resolved, docRoot: host.documentRoot, port: port)
            }
        }

        // 3. Generate httpd.conf
        let confContent = Self.generateHttpdConfig(
            config: config,
            layout: layout,
            defaultPHP: defaultPHP,
            phpByID: phpByID,
            fpmSocketByVersionID: socketByVersionID,
            cliFallbackPortByHostKey: cliFallbackPorts,
            sslEnabled: sslReady,
            loadDynamicModules: !resolvedHttpd.isStaticBundled
        )
        try confContent.write(to: layout.httpdConf, atomically: true, encoding: .utf8)

        // 4. Validate Apache config syntax before launch
        let syntax = try await ProcessRunner.run(
            executable: resolvedHttpd.path,
            arguments: ["-t", "-f", layout.httpdConf.path]
        )
        guard syntax.succeeded else {
            await stop()
            throw ApacheManagerError.configSyntaxError(syntax.stderr.isEmpty ? syntax.stdout : syntax.stderr)
        }

        // 5. Launch Apache in foreground mode managed by AirAMP
        let proc = try ProcessRunner.spawnDaemon(
            executable: resolvedHttpd.path,
            arguments: ["-f", layout.httpdConf.path, "-D", "FOREGROUND"],
            logFile: layout.apacheErrorLogFile
        )

        lock.withLock {
            self.httpdProcess = proc
        }

        // Wait briefly to confirm Apache stays alive and binds the port
        try await Task.sleep(nanoseconds: 450_000_000)
        if !proc.isRunning {
            let tail = (try? String(contentsOf: layout.apacheErrorLogFile, encoding: .utf8))?.suffix(600) ?? ""
            await stop()
            throw ApacheManagerError.startupFailed(tail.isEmpty ? "Apache exited unexpectedly." : String(tail))
        }

        layout.appendAppLog("Apache started on port \(config.httpPort)\(sslReady ? " (HTTPS: \(config.httpsPort))" : "") with \(neededFPMVersions.count) PHP-FPM pool(s)")
    }

    func stop() async {
        let (currentHttpd, currentFPMs, currentCLIs, sockets) = lock.withLock {
            let snapshot = (httpdProcess, Array(fpmProcesses.values), cliServerProcesses, activeSockets)
            httpdProcess = nil
            fpmProcesses.removeAll()
            cliServerProcesses.removeAll()
            activeSockets.removeAll()
            return snapshot
        }

        if let currentHttpd, currentHttpd.isRunning {
            await ProcessRunner.terminatePID(currentHttpd.processIdentifier)
        }
        if let pid = ProcessRunner.readPID(from: layout.httpdPidFile) {
            await ProcessRunner.terminatePID(pid)
            try? FileManager.default.removeItem(at: layout.httpdPidFile)
        }

        for proc in currentFPMs where proc.isRunning {
            await ProcessRunner.terminatePID(proc.processIdentifier)
        }
        for proc in currentCLIs where proc.isRunning {
            await ProcessRunner.terminatePID(proc.processIdentifier)
        }

        // Clean any leftover php-fpm PID files
        if let runItems = try? FileManager.default.contentsOfDirectory(at: layout.runDir, includingPropertiesForKeys: nil) {
            for item in runItems where item.lastPathComponent.hasPrefix("php-fpm-") && item.pathExtension == "pid" {
                if let pid = ProcessRunner.readPID(from: item) {
                    await ProcessRunner.terminatePID(pid)
                }
                try? FileManager.default.removeItem(at: item)
            }
        }

        for sock in sockets {
            try? FileManager.default.removeItem(atPath: sock)
        }
    }

    func stopSync() {
        lock.lock()
        let currentHttpd = httpdProcess
        let currentFPMs = Array(fpmProcesses.values)
        let currentCLIs = cliServerProcesses
        let sockets = activeSockets
        httpdProcess = nil
        fpmProcesses.removeAll()
        cliServerProcesses.removeAll()
        activeSockets.removeAll()
        lock.unlock()

        if let currentHttpd, currentHttpd.isRunning {
            ProcessRunner.terminatePIDSync(currentHttpd.processIdentifier)
        }
        if let pid = ProcessRunner.readPID(from: layout.httpdPidFile) {
            ProcessRunner.terminatePIDSync(pid)
            try? FileManager.default.removeItem(at: layout.httpdPidFile)
        }
        for proc in currentFPMs where proc.isRunning {
            ProcessRunner.terminatePIDSync(proc.processIdentifier)
        }
        for proc in currentCLIs where proc.isRunning {
            ProcessRunner.terminatePIDSync(proc.processIdentifier)
        }
        for sock in sockets {
            try? FileManager.default.removeItem(atPath: sock)
        }
    }

    // MARK: - PHP-FPM & CLI Workers

    private func startPHPFPM(for version: InstalledPHPVersion) throws -> String {
        guard let fpmPath = version.fpmPath else {
            throw ApacheManagerError.startupFailed("PHP \(version.version) has no php-fpm binary.")
        }

        let iniURL = try phpManager.ensureIniFile(for: version)
        let socketURL = layout.phpFPMSocket(forVersionID: version.id)
        let pidURL = layout.phpFPMPidFile(forVersionID: version.id)
        let confURL = layout.phpFPMConfFile(forVersionID: version.id)

        if FileManager.default.fileExists(atPath: socketURL.path) {
            try? FileManager.default.removeItem(at: socketURL)
        }

        let fpmConf = """
        [global]
        pid = \(pidURL.path)
        error_log = \(layout.phpErrorLogFile.path)
        daemonize = no

        [www]
        listen = \(socketURL.path)
        listen.mode = 0666
        pm = ondemand
        pm.max_children = 12
        pm.process_idle_timeout = 30s
        pm.max_requests = 500
        clear_env = no
        catch_workers_output = yes
        decorate_workers_output = no
        php_admin_value[error_log] = \(layout.phpErrorLogFile.path)
        php_admin_flag[log_errors] = on
        """
        try fpmConf.write(to: confURL, atomically: true, encoding: .utf8)

        let proc = try ProcessRunner.spawnDaemon(
            executable: fpmPath,
            arguments: ["-y", confURL.path, "-c", iniURL.path, "--nodaemonize"],
            logFile: layout.phpErrorLogFile
        )

        lock.lock()
        fpmProcesses[version.id] = proc
        activeSockets.append(socketURL.path)
        lock.unlock()

        layout.appendAppLog("Started PHP-FPM \(version.version) on \(socketURL.path)")
        return socketURL.path
    }

    private func startCLIFallbackServer(for version: InstalledPHPVersion, docRoot: String, port: Int) throws {
        let iniURL = try phpManager.ensureIniFile(for: version)
        let proc = try ProcessRunner.spawnDaemon(
            executable: version.cliPath,
            arguments: ["-c", iniURL.path, "-S", "127.0.0.1:\(port)", "-t", docRoot],
            logFile: layout.phpErrorLogFile
        )
        lock.lock()
        cliServerProcesses.append(proc)
        lock.unlock()
        layout.appendAppLog("Started PHP CLI server \(version.version) on 127.0.0.1:\(port)")
    }

    // MARK: - SSL Self-Signed Certificate Generation

    func ensureSSLCertificate(config: AppConfig) async throws {
        var domains: Set<String> = ["localhost"]
        for host in config.virtualHosts where host.isEnabled {
            let trimmed = host.serverName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                domains.insert(trimmed)
            }
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: layout.sslCertFile.path),
           fm.fileExists(atPath: layout.sslKeyFile.path),
           domains == lastGeneratedCertDomains {
            return
        }

        let sortedDomains = domains.sorted()
        var sanLines: [String] = []
        for (idx, domain) in sortedDomains.enumerated() {
            sanLines.append("DNS.\(idx + 1) = \(domain)")
        }
        sanLines.append("IP.1 = 127.0.0.1")
        sanLines.append("IP.2 = ::1")

        let opensslConf = """
        [req]
        default_bits = 2048
        prompt = no
        default_md = sha256
        distinguished_name = dn
        x509_extensions = v3_req

        [dn]
        C = US
        O = AirAMP Local Dev
        CN = localhost

        [v3_req]
        subjectAltName = @alt_names
        basicConstraints = CA:FALSE
        keyUsage = digitalSignature, keyEncipherment
        extendedKeyUsage = serverAuth

        [alt_names]
        \(sanLines.joined(separator: "\n"))
        """

        let confURL = layout.sslDir.appendingPathComponent("openssl.cnf")
        try opensslConf.write(to: confURL, atomically: true, encoding: .utf8)

        let res = try await ProcessRunner.run(
            executable: "/usr/bin/openssl",
            arguments: [
                "req", "-x509", "-nodes", "-days", "3650",
                "-newkey", "rsa:2048",
                "-keyout", layout.sslKeyFile.path,
                "-out", layout.sslCertFile.path,
                "-config", confURL.path
            ]
        )

        if res.succeeded {
            lastGeneratedCertDomains = domains
            layout.appendAppLog("Generated local SSL certificate for: \(sortedDomains.joined(separator: ", "))")
        } else {
            throw ApacheManagerError.startupFailed("OpenSSL failed: \(res.stderr)")
        }
    }

    // MARK: - Config Generation (Pure & Testable)

    static func collectListenPorts(config: AppConfig) -> [Int] {
        var ports = Set<Int>()
        ports.insert(config.httpPort)
        if config.enableSSL {
            ports.insert(config.httpsPort)
        }
        for host in config.virtualHosts where host.isEnabled {
            if let custom = host.customPort, custom > 0 {
                ports.insert(custom)
            }
        }
        return ports.sorted()
    }

    static func generateHttpdConfig(
        config: AppConfig,
        layout: DirectoryLayout,
        defaultPHP: InstalledPHPVersion?,
        phpByID: [String: InstalledPHPVersion],
        fpmSocketByVersionID: [String: String],
        cliFallbackPortByHostKey: [String: Int],
        sslEnabled: Bool,
        loadDynamicModules: Bool = true
    ) -> String {
        let listenPorts = collectListenPorts(config: config)
        let listenDirectives = listenPorts.map { "Listen \($0)" }.joined(separator: "\n")

        let mimeTypesPath = FileManager.default.fileExists(atPath: "/private/etc/apache2/mime.types")
            ? "/private/etc/apache2/mime.types"
            : "/etc/apache2/mime.types"

        let sslConfig: String
        if sslEnabled {
            let sslLoads = loadDynamicModules ? """
            LoadModule ssl_module \(modulesDir)/mod_ssl.so
            LoadModule socache_shmcb_module \(modulesDir)/mod_socache_shmcb.so
            """ : ""
            sslConfig = """
            \(sslLoads)
            SSLSessionCache "shmcb:\(layout.runDir.path)/ssl_scache(512000)"
            SSLSessionCacheTimeout 300
            """
        } else {
            sslConfig = ""
        }

        let coreModuleLoads = loadDynamicModules ? """
        LoadModule mpm_event_module \(modulesDir)/mod_mpm_event.so
        LoadModule unixd_module \(modulesDir)/mod_unixd.so
        LoadModule slotmem_shm_module \(modulesDir)/mod_slotmem_shm.so
        LoadModule authn_core_module \(modulesDir)/mod_authn_core.so
        LoadModule authz_core_module \(modulesDir)/mod_authz_core.so
        LoadModule authz_host_module \(modulesDir)/mod_authz_host.so
        LoadModule access_compat_module \(modulesDir)/mod_access_compat.so
        LoadModule log_config_module \(modulesDir)/mod_log_config.so
        LoadModule env_module \(modulesDir)/mod_env.so
        LoadModule headers_module \(modulesDir)/mod_headers.so
        LoadModule setenvif_module \(modulesDir)/mod_setenvif.so
        LoadModule mime_module \(modulesDir)/mod_mime.so
        LoadModule autoindex_module \(modulesDir)/mod_autoindex.so
        LoadModule dir_module \(modulesDir)/mod_dir.so
        LoadModule alias_module \(modulesDir)/mod_alias.so
        LoadModule rewrite_module \(modulesDir)/mod_rewrite.so
        LoadModule proxy_module \(modulesDir)/mod_proxy.so
        LoadModule proxy_fcgi_module \(modulesDir)/mod_proxy_fcgi.so
        LoadModule proxy_http_module \(modulesDir)/mod_proxy_http.so
        """ : "# Using bundled static Apache 2.4 (modules compiled in)"

        func phpHandlerBlock(forHostKey hostKey: String, resolvedPHP: InstalledPHPVersion?) -> String {
            guard let resolvedPHP else { return "    # No PHP version configured" }
            if let socketPath = fpmSocketByVersionID[resolvedPHP.id] {
                return """
                    <FilesMatch \\.php$>
                        SetHandler "proxy:unix:\(socketPath)|fcgi://localhost/"
                    </FilesMatch>
                """
            }
            if let cliPort = cliFallbackPortByHostKey[hostKey] {
                return """
                    ProxyPreserveHost On
                    ProxyPassMatch ^/(.*\\.php(/.*)?)$ http://127.0.0.1:\(cliPort)/$1
                """
            }
            return "    # PHP worker not attached"
        }

        let defaultHandler = phpHandlerBlock(forHostKey: "default", resolvedPHP: defaultPHP)

        let webStartAlias = """
            Alias /phpMyAdmin "\(layout.phpMyAdminDir.path)"
            Alias /phpmyadmin "\(layout.phpMyAdminDir.path)"
            <Directory "\(layout.phpMyAdminDir.path)">
                Options Indexes FollowSymLinks
                AllowOverride All
                Require all granted
            </Directory>
            Alias /_airamp "\(layout.webStartDir.path)"
            <Directory "\(layout.webStartDir.path)">
                Options Indexes FollowSymLinks
                AllowOverride All
                Require all granted
            </Directory>
        """

        var vhostBlocks: [String] = []

        func directoryBlocks(for rawPath: String) -> String {
            let resolved = URL(fileURLWithPath: rawPath).resolvingSymlinksInPath().path
            var blocks = """
                <Directory "\(rawPath)">
                    Options Indexes FollowSymLinks MultiViews
                    AllowOverride All
                    CGIPassAuth On
                    Require all granted
                </Directory>
            """
            if resolved != rawPath {
                blocks += """

                <Directory "\(resolved)">
                    Options Indexes FollowSymLinks MultiViews
                    AllowOverride All
                    CGIPassAuth On
                    Require all granted
                </Directory>
            """
            }
            return blocks
        }

        // Default HTTP VirtualHost
        vhostBlocks.append("""
        <VirtualHost *:\(config.httpPort)>
            ServerName localhost
            DocumentRoot "\(config.documentRoot)"
        \(directoryBlocks(for: config.documentRoot))
        \(webStartAlias)
        \(defaultHandler)
        </VirtualHost>
        """)

        // Default HTTPS VirtualHost
        if sslEnabled {
            vhostBlocks.append("""
            <VirtualHost *:\(config.httpsPort)>
                ServerName localhost
                DocumentRoot "\(config.documentRoot)"
                SSLEngine on
                SSLCertificateFile "\(layout.sslCertFile.path)"
                SSLCertificateKeyFile "\(layout.sslKeyFile.path)"
            \(directoryBlocks(for: config.documentRoot))
            \(webStartAlias)
            \(defaultHandler)
            </VirtualHost>
            """)
        }

        // User Virtual Hosts (Unlimited!)
        for host in config.virtualHosts where host.isEnabled {
            let resolvedPHP = host.phpVersionID.flatMap { phpByID[$0] } ?? defaultPHP
            let handler = phpHandlerBlock(forHostKey: host.id.uuidString, resolvedPHP: resolvedPHP)
            let httpPort = host.customPort ?? config.httpPort
            let serverName = host.serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "localhost"
                : host.serverName.trimmingCharacters(in: .whitespacesAndNewlines)

            vhostBlocks.append("""
            # Site: \(host.name)
            <VirtualHost *:\(httpPort)>
                ServerName \(serverName)
                DocumentRoot "\(host.documentRoot)"
            \(directoryBlocks(for: host.documentRoot))
            \(webStartAlias)
            \(handler)
            </VirtualHost>
            """)

            if sslEnabled && host.enableSSL {
                vhostBlocks.append("""
                # Site (HTTPS): \(host.name)
                <VirtualHost *:\(config.httpsPort)>
                    ServerName \(serverName)
                    DocumentRoot "\(host.documentRoot)"
                    SSLEngine on
                    SSLCertificateFile "\(layout.sslCertFile.path)"
                    SSLCertificateKeyFile "\(layout.sslKeyFile.path)"
                \(directoryBlocks(for: host.documentRoot))
                \(webStartAlias)
                \(handler)
                </VirtualHost>
                """)
            }
        }

        return """
        # Generated automatically by AirAMP — do not edit manually.
        ServerRoot "\(layout.baseDir.path)"
        ServerName 127.0.0.1
        PidFile "\(layout.httpdPidFile.path)"
        Mutex "file:\(layout.runDir.path)" default

        \(listenDirectives)

        \(coreModuleLoads)
        \(sslConfig)

        ErrorLog "\(layout.apacheErrorLogFile.path)"
        LogLevel warn
        LogFormat "%h %l %u %t \\"%r\\" %>s %b" common
        CustomLog "\(layout.apacheAccessLogFile.path)" common

        TypesConfig "\(mimeTypesPath)"
        AddType application/x-compress .Z
        AddType application/x-gzip .gz .tgz
        DirectoryIndex index.php index.html index.htm

        <Directory />
            AllowOverride none
            Require all denied
        </Directory>

        <Files ".ht*">
            Require all denied
        </Files>

        \(vhostBlocks.joined(separator: "\n\n"))
        """
    }
}
