import Foundation

enum DatabaseEngineKind: String, Sendable {
    case mariadb = "MariaDB"
    case mysql = "MySQL"
}

struct DetectedDatabaseBinary: Equatable, Sendable {
    let kind: DatabaseEngineKind
    let daemonPath: String       // mysqld or mariadbd
    let clientPath: String?      // mysql or mariadb
    let installDBPath: String?   // mariadb-install-db / mysql_install_db (optional, MySQL 8 uses mysqld --initialize-insecure)
    let baseDir: String
    let sourceLabel: String
}

enum DatabaseManagerError: LocalizedError {
    case binaryNotFound
    case initializationFailed(String)
    case portInUse(Int)
    case startupFailed(String)
    case queryFailed(String)
    case downloadFailed(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "No MySQL or MariaDB installation found. Click 'Install MySQL Server' in the Database tab to install it automatically."
        case .initializationFailed(let msg):
            return "Database initialization failed: \(msg)"
        case .portInUse(let port):
            return "Database port \(port) is already in use."
        case .startupFailed(let msg):
            return "Database server failed to start: \(msg)"
        case .queryFailed(let msg):
            return "Database query failed: \(msg)"
        case .downloadFailed(let msg):
            return "Download failed: \(msg)"
        }
    }
}

final class DatabaseManager: @unchecked Sendable {
    let layout: DirectoryLayout

    private let lock = NSLock()
    private var dbProcess: Process?

    init(layout: DirectoryLayout) {
        self.layout = layout
    }

    var isRunning: Bool {
        lock.lock()
        let running = dbProcess?.isRunning ?? false
        lock.unlock()
        if running { return true }
        if let pid = ProcessRunner.readPID(from: layout.mysqlPidFile) {
            return ProcessRunner.isProcessRunning(pid: pid)
        }
        return false
    }

    var isPhpMyAdminInstalled: Bool {
        FileManager.default.fileExists(atPath: layout.phpMyAdminDir.appendingPathComponent("index.php").path)
    }

    // MARK: - Detection

    func detectBinary(customBinDir: String? = nil) -> DetectedDatabaseBinary? {
        let fm = FileManager.default

        var searchRoots: [(dir: String, label: String)] = []

        // 1. Custom user path
        if let customBinDir, !customBinDir.isEmpty {
            searchRoots.append((customBinDir, "Custom"))
        }

        // 2. AirAMP Managed portable MySQL
        searchRoots.append((layout.dbBinDir.path, "Managed"))

        // 3. Homebrew (Apple Silicon & Intel)
        for prefix in ["/opt/homebrew", "/usr/local"] {
            searchRoots.append(("\(prefix)/opt/mariadb", "Homebrew MariaDB"))
            searchRoots.append(("\(prefix)/opt/mysql", "Homebrew MySQL"))
            searchRoots.append(("\(prefix)/opt/mysql@8.4", "Homebrew MySQL 8.4"))
            searchRoots.append(("\(prefix)/opt/mysql@8.0", "Homebrew MySQL 8.0"))
        }

        // 4. Official MySQL macOS package & MAMP
        searchRoots.append(("/usr/local/mysql", "System MySQL"))
        searchRoots.append(("/Applications/MAMP/Library", "MAMP MySQL"))

        for (root, label) in searchRoots {
            // Check MariaDB first
            let mariaCandidates = [
                "\(root)/bin/mariadbd",
                "\(root)/sbin/mariadbd",
                "\(root)/mariadbd"
            ]
            for daemon in mariaCandidates where fm.isExecutableFile(atPath: daemon) {
                let binDir = URL(fileURLWithPath: daemon).deletingLastPathComponent().path
                let client = ["\(binDir)/mariadb", "\(binDir)/mysql"].first { fm.isExecutableFile(atPath: $0) }
                let installDB = ["\(binDir)/mariadb-install-db", "\(binDir)/mysql_install_db", "\(root)/scripts/mariadb-install-db"]
                    .first { fm.isExecutableFile(atPath: $0) }
                let baseDir = binDir.hasSuffix("/bin") || binDir.hasSuffix("/sbin")
                    ? URL(fileURLWithPath: binDir).deletingLastPathComponent().path
                    : root
                return DetectedDatabaseBinary(
                    kind: .mariadb,
                    daemonPath: daemon,
                    clientPath: client,
                    installDBPath: installDB,
                    baseDir: baseDir,
                    sourceLabel: label
                )
            }

            // Check MySQL
            let mysqlCandidates = [
                "\(root)/bin/mysqld",
                "\(root)/sbin/mysqld",
                "\(root)/mysqld"
            ]
            for daemon in mysqlCandidates where fm.isExecutableFile(atPath: daemon) {
                let binDir = URL(fileURLWithPath: daemon).deletingLastPathComponent().path
                let client = ["\(binDir)/mysql", "\(binDir)/mariadb"].first { fm.isExecutableFile(atPath: $0) }
                let installDB = ["\(binDir)/mysql_install_db"].first { fm.isExecutableFile(atPath: $0) }
                let baseDir = binDir.hasSuffix("/bin") || binDir.hasSuffix("/sbin")
                    ? URL(fileURLWithPath: binDir).deletingLastPathComponent().path
                    : root
                return DetectedDatabaseBinary(
                    kind: .mysql,
                    daemonPath: daemon,
                    clientPath: client,
                    installDBPath: installDB,
                    baseDir: baseDir,
                    sourceLabel: label
                )
            }
        }

        return nil
    }

    // MARK: - Start / Stop

    func start(config: AppConfig) async throws {
        guard let binary = detectBinary(customBinDir: config.customMySQLBinDir) else {
            throw DatabaseManagerError.binaryNotFound
        }

        try layout.ensureDirectories()
        await stop()

        if ProcessRunner.isPortInUse(config.mysqlPort) {
            throw DatabaseManagerError.portInUse(config.mysqlPort)
        }

        // Initialize isolated data directory if needed
        let mysqlSystemDir = layout.dbDataDir.appendingPathComponent("mysql", isDirectory: true)
        if !FileManager.default.fileExists(atPath: mysqlSystemDir.path) {
            try await initializeDataDirectory(binary: binary)
        }

        // Write isolated my.cnf
        let myCnf = """
        [mysqld]
        basedir = \(binary.baseDir)
        datadir = \(layout.dbDataDir.path)
        port = \(config.mysqlPort)
        bind-address = 127.0.0.1
        socket = \(layout.mysqlSocketFile.path)
        pid-file = \(layout.mysqlPidFile.path)
        log-error = \(layout.databaseLogFile.path)
        mysqlx = 0
        character-set-server = utf8mb4
        collation-server = utf8mb4_unicode_ci
        max_allowed_packet = 128M
        """
        try myCnf.write(to: layout.mysqlConf, atomically: true, encoding: .utf8)

        if FileManager.default.fileExists(atPath: layout.mysqlSocketFile.path) {
            try? FileManager.default.removeItem(at: layout.mysqlSocketFile)
        }

        let proc = try ProcessRunner.spawnDaemon(
            executable: binary.daemonPath,
            arguments: ["--defaults-file=\(layout.mysqlConf.path)"],
            logFile: layout.databaseLogFile
        )

        lock.withLock {
            self.dbProcess = proc
        }

        // Wait up to 8 seconds for DB port to accept connections
        var ready = false
        for _ in 0..<40 {
            if !proc.isRunning { break }
            if ProcessRunner.isPortInUse(config.mysqlPort) {
                ready = true
                break
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }

        guard ready else {
            let tail = (try? String(contentsOf: layout.databaseLogFile, encoding: .utf8))?.suffix(600) ?? ""
            await stop()
            throw DatabaseManagerError.startupFailed(tail.isEmpty ? "Database did not open port \(config.mysqlPort)." : String(tail))
        }

        // Ensure MAMP default root/root password works on fresh init
        await configureRootPasswordIfNeeded(binary: binary, config: config)
        layout.appendAppLog("\(binary.kind.rawValue) started on 127.0.0.1:\(config.mysqlPort)")
    }

    func stop() async {
        let current = lock.withLock {
            let p = dbProcess
            dbProcess = nil
            return p
        }

        if let current, current.isRunning {
            await ProcessRunner.terminatePID(current.processIdentifier, waitTimeoutSeconds: 5.0)
        }
        if let pid = ProcessRunner.readPID(from: layout.mysqlPidFile) {
            await ProcessRunner.terminatePID(pid, waitTimeoutSeconds: 5.0)
            try? FileManager.default.removeItem(at: layout.mysqlPidFile)
        }
        try? FileManager.default.removeItem(at: layout.mysqlSocketFile)
    }

    func stopSync() {
        lock.lock()
        let current = dbProcess
        dbProcess = nil
        lock.unlock()

        if let current, current.isRunning {
            ProcessRunner.terminatePIDSync(current.processIdentifier)
        }
        if let pid = ProcessRunner.readPID(from: layout.mysqlPidFile) {
            ProcessRunner.terminatePIDSync(pid)
            try? FileManager.default.removeItem(at: layout.mysqlPidFile)
        }
        try? FileManager.default.removeItem(at: layout.mysqlSocketFile)
    }

    private func initializeDataDirectory(binary: DetectedDatabaseBinary) async throws {
        layout.appendAppLog("Initializing \(binary.kind.rawValue) data directory…")
        let result: CommandResult
        if binary.kind == .mariadb, let installDB = binary.installDBPath {
            result = try await ProcessRunner.run(
                executable: installDB,
                arguments: [
                    "--basedir=\(binary.baseDir)",
                    "--datadir=\(layout.dbDataDir.path)",
                    "--auth-root-authentication-method=normal"
                ]
            )
        } else {
            result = try await ProcessRunner.run(
                executable: binary.daemonPath,
                arguments: [
                    "--initialize-insecure",
                    "--basedir=\(binary.baseDir)",
                    "--datadir=\(layout.dbDataDir.path)"
                ]
            )
        }
        guard result.succeeded else {
            throw DatabaseManagerError.initializationFailed(result.stderr.isEmpty ? result.stdout : result.stderr)
        }
    }

    private func configureRootPasswordIfNeeded(binary: DetectedDatabaseBinary, config: AppConfig) async {
        guard let client = binary.clientPath else { return }
        let password = config.mysqlRootPassword.replacingOccurrences(of: "'", with: "\\'")
        // Try connecting with empty password (freshly initialized); if it succeeds, set root password to config.mysqlRootPassword
        let sql: String
        if binary.kind == .mariadb {
            sql = "ALTER USER 'root'@'localhost' IDENTIFIED BY '\(password)'; CREATE USER IF NOT EXISTS 'root'@'127.0.0.1' IDENTIFIED BY '\(password)'; GRANT ALL PRIVILEGES ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION; FLUSH PRIVILEGES;"
        } else {
            sql = "ALTER USER 'root'@'localhost' IDENTIFIED BY '\(password)'; CREATE USER IF NOT EXISTS 'root'@'127.0.0.1' IDENTIFIED BY '\(password)'; GRANT ALL PRIVILEGES ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION; FLUSH PRIVILEGES;"
        }
        _ = try? await ProcessRunner.run(
            executable: client,
            arguments: ["--protocol=TCP", "-h", "127.0.0.1", "-P", "\(config.mysqlPort)", "-u", "root", "-e", sql]
        )
    }

    // MARK: - Database Operations

    func listDatabases(config: AppConfig) async throws -> [String] {
        guard let binary = detectBinary(customBinDir: config.customMySQLBinDir),
              let client = binary.clientPath else {
            return []
        }
        let res = try await runSQL("SHOW DATABASES;", client: client, config: config)
        let systemDBs: Set<String> = ["information_schema", "performance_schema", "mysql", "sys"]
        return res.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !systemDBs.contains($0.lowercased()) }
            .sorted()
    }

    func createDatabase(named name: String, config: AppConfig) async throws {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.range(of: #"^[A-Za-z0-9_]+$"#, options: .regularExpression) != nil else {
            throw DatabaseManagerError.queryFailed("Database name may only contain letters, numbers, and underscores.")
        }
        guard let binary = detectBinary(customBinDir: config.customMySQLBinDir),
              let client = binary.clientPath else {
            throw DatabaseManagerError.binaryNotFound
        }
        _ = try await runSQL("CREATE DATABASE `\(cleaned)` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;", client: client, config: config)
        layout.appendAppLog("Created database '\(cleaned)'")
    }

    func dropDatabase(named name: String, config: AppConfig) async throws {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.range(of: #"^[A-Za-z0-9_]+$"#, options: .regularExpression) != nil else {
            throw DatabaseManagerError.queryFailed("Invalid database name.")
        }
        guard let binary = detectBinary(customBinDir: config.customMySQLBinDir),
              let client = binary.clientPath else {
            throw DatabaseManagerError.binaryNotFound
        }
        _ = try await runSQL("DROP DATABASE `\(cleaned)`;", client: client, config: config)
        layout.appendAppLog("Dropped database '\(cleaned)'")
    }

    private func runSQL(_ sql: String, client: String, config: AppConfig) async throws -> CommandResult {
        var args = ["--protocol=TCP", "-h", "127.0.0.1", "-P", "\(config.mysqlPort)", "-u", "root", "-N", "-B", "-e", sql]
        var env: [String: String] = [:]
        if !config.mysqlRootPassword.isEmpty {
            env["MYSQL_PWD"] = config.mysqlRootPassword
        }
        var res = try await ProcessRunner.run(executable: client, arguments: args, environment: env)
        if !res.succeeded && !config.mysqlRootPassword.isEmpty {
            // Fallback try without password in case user has empty root password
            args = ["--protocol=TCP", "-h", "127.0.0.1", "-P", "\(config.mysqlPort)", "-u", "root", "-N", "-B", "-e", sql]
            res = try await ProcessRunner.run(executable: client, arguments: args)
        }
        guard res.succeeded else {
            throw DatabaseManagerError.queryFailed(res.stderr.isEmpty ? "SQL execution failed." : res.stderr)
        }
        return res
    }

    // MARK: - phpMyAdmin Bundled & One-Click Installer

    /// Automatically extracts and configures the pre-bundled phpMyAdmin archive inside
    /// `AirAMP.app/Contents/Resources/phpmyadmin.tar.gz` on first launch (100% offline).
    @discardableResult
    func installBundledPhpMyAdminIfNeeded(config: AppConfig) async -> Bool {
        if isPhpMyAdminInstalled {
            try? layout.writePhpMyAdminConfig(config: config)
            return true
        }
        guard let bundledArchive = Bundle.main.resourceURL?.appendingPathComponent("phpmyadmin.tar.gz"),
              FileManager.default.fileExists(atPath: bundledArchive.path) else {
            return false
        }

        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory
            .appendingPathComponent("airamp-bundled-pma-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmpDir) }

        do {
            try layout.ensureDirectories()
            let extractDir = tmpDir.appendingPathComponent("extract", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let tar = try await ProcessRunner.run(
                executable: "/usr/bin/tar",
                arguments: ["-xzf", bundledArchive.path, "-C", extractDir.path]
            )
            guard tar.succeeded else {
                layout.appendAppLog("Bundled phpMyAdmin extraction failed: \(tar.stderr)")
                return false
            }

            guard let topFolder = (try? fm.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: [.isDirectoryKey]))?
                .first(where: { $0.hasDirectoryPath }) else {
                return false
            }

            if fm.fileExists(atPath: layout.phpMyAdminDir.path) {
                try fm.removeItem(at: layout.phpMyAdminDir)
            }
            try fm.moveItem(at: topFolder, to: layout.phpMyAdminDir)
            try layout.writePhpMyAdminConfig(config: config)
            try? layout.scaffoldDefaultFiles(config: config)
            layout.appendAppLog("Pre-installed bundled phpMyAdmin at \(layout.phpMyAdminDir.path)")
            return true
        } catch {
            layout.appendAppLog("Bundled phpMyAdmin setup failed: \(error.localizedDescription)")
            return false
        }
    }

    func installPhpMyAdmin(
        config: AppConfig,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        try layout.ensureDirectories()
        let fm = FileManager.default

        onProgress(0.05, "Checking latest phpMyAdmin release…")
        var versionsToTry: [String] = []

        // Query official phpMyAdmin version metadata
        let metaURLs = [
            URL(string: "https://www.phpmyadmin.net/home_page/version.json")!,
            URL(string: "https://www.phpmyadmin.net/version.json")!
        ]
        let metaSession = URLSession(configuration: .ephemeral)
        for metaURL in metaURLs {
            var req = URLRequest(url: metaURL)
            req.setValue("AirAMP/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await metaSession.data(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let version = obj["version"] as? String, !version.isEmpty {
                versionsToTry.append(version)
                break
            }
        }
        for fallback in ["5.2.3", "5.2.2", "5.2.1"] where !versionsToTry.contains(fallback) {
            versionsToTry.append(fallback)
        }

        var candidateURLs: [URL] = []
        for ver in versionsToTry {
            if let allLang = URL(string: "https://files.phpmyadmin.net/phpMyAdmin/\(ver)/phpMyAdmin-\(ver)-all-languages.tar.gz") {
                candidateURLs.append(allLang)
            }
            if let en = URL(string: "https://files.phpmyadmin.net/phpMyAdmin/\(ver)/phpMyAdmin-\(ver)-english.tar.gz") {
                candidateURLs.append(en)
            }
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("airamp-pma-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let archivePath = tmpDir.appendingPathComponent("phpmyadmin.tar.gz")
        var downloaded = false
        var lastError = "Unable to reach files.phpmyadmin.net"

        for url in candidateURLs {
            onProgress(0.10, "Downloading \(url.lastPathComponent)…")
            do {
                let delegate = DBDownloadDelegate { frac in
                    onProgress(0.10 + frac * 0.70, "Downloading phpMyAdmin (\(Int(frac * 100))%)…")
                }
                let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }

                var req = URLRequest(url: url)
                req.setValue("AirAMP/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
                let (tempFile, resp) = try await session.download(for: req)
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                    lastError = "HTTP \(code) from \(url.host ?? "phpmyadmin.net")"
                    continue
                }
                let size = (try? fm.attributesOfItem(atPath: tempFile.path)[.size] as? Int64) ?? 0
                guard size > 1_000_000 else { continue }

                if fm.fileExists(atPath: archivePath.path) { try fm.removeItem(at: archivePath) }
                try fm.moveItem(at: tempFile, to: archivePath)
                downloaded = true
                break
            } catch {
                lastError = error.localizedDescription
            }
        }

        guard downloaded else {
            throw DatabaseManagerError.downloadFailed(lastError)
        }

        onProgress(0.84, "Extracting phpMyAdmin…")
        let extractDir = tmpDir.appendingPathComponent("extract", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let tar = try await ProcessRunner.run(
            executable: "/usr/bin/tar",
            arguments: ["-xzf", archivePath.path, "-C", extractDir.path]
        )
        guard tar.succeeded else {
            throw DatabaseManagerError.downloadFailed("Extraction failed: \(tar.stderr)")
        }

        guard let topFolder = (try? fm.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: [.isDirectoryKey]))?
            .first(where: { $0.hasDirectoryPath }) else {
            throw DatabaseManagerError.downloadFailed("Unexpected phpMyAdmin archive layout.")
        }

        onProgress(0.94, "Configuring phpMyAdmin for AirAMP…")
        if fm.fileExists(atPath: layout.phpMyAdminDir.path) {
            try fm.removeItem(at: layout.phpMyAdminDir)
        }
        try fm.moveItem(at: topFolder, to: layout.phpMyAdminDir)
        try layout.writePhpMyAdminConfig(config: config)

        onProgress(1.0, "phpMyAdmin installed!")
        layout.appendAppLog("Installed and auto-configured phpMyAdmin at \(layout.phpMyAdminDir.path)")
    }

    // MARK: - Portable MySQL Community Server One-Click Installer

    static func parseMySQLDownloadFilenames(_ html: String, arch: String) -> [URL] {
        let escapedArch = NSRegularExpression.escapedPattern(for: arch)
        let pattern = #"mysql-(\d+\.\d+)\.(\d+)-macos\d+-\#(escapedArch)\.(tar\.gz|dmg)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        var seen = Set<String>()
        var matches: [(majorMinor: String, patch: Int, filename: String, isTar: Bool)] = []
        let range = NSRange(html.startIndex..., in: html)

        for match in regex.matches(in: html, range: range) {
            guard let fullRange = Range(match.range(at: 0), in: html),
                  let mmRange = Range(match.range(at: 1), in: html),
                  let patchRange = Range(match.range(at: 2), in: html),
                  let extRange = Range(match.range(at: 3), in: html) else {
                continue
            }
            let filename = String(html[fullRange])
            guard seen.insert(filename).inserted else { continue }
            let mm = String(html[mmRange])
            let patch = Int(html[patchRange]) ?? 0
            let isTar = String(html[extRange]).lowercased() == "tar.gz"
            matches.append((mm, patch, filename, isTar))
        }

        // Prefer 8.4 LTS, then newest patch, then tar.gz over dmg
        matches.sort { a, b in
            if a.majorMinor != b.majorMinor {
                if a.majorMinor == "8.4" { return true }
                if b.majorMinor == "8.4" { return false }
                return a.majorMinor > b.majorMinor
            }
            if a.patch != b.patch { return a.patch > b.patch }
            return a.isTar && !b.isTar
        }

        var urls: [URL] = []
        for item in matches {
            if let cdn = URL(string: "https://cdn.mysql.com/Downloads/MySQL-\(item.majorMinor)/\(item.filename)") {
                urls.append(cdn)
            }
            if let archive = URL(string: "https://downloads.mysql.com/archives/get/p/23/file/\(item.filename)") {
                urls.append(archive)
            }
        }
        return urls
    }

    private func resolveMySQLDownloadCandidates() async -> [URL] {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif

        var urls: [URL] = []

        // 1. Dynamically discover latest live MySQL macOS builds from dev.mysql.com
        let discoveryPages = [
            "https://dev.mysql.com/downloads/mysql/?os=33",
            "https://dev.mysql.com/downloads/mysql/8.4.html?os=33"
        ]
        let sessionCfg = URLSessionConfiguration.ephemeral
        sessionCfg.timeoutIntervalForRequest = 12
        let session = URLSession(configuration: sessionCfg)

        for page in discoveryPages {
            guard let pageURL = URL(string: page) else { continue }
            var req = URLRequest(url: pageURL)
            req.setValue("Mozilla/5.0 (Macintosh; Mac OS X) AirAMP/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let html = String(data: data, encoding: .utf8) {
                urls.append(contentsOf: Self.parseMySQLDownloadFilenames(html, arch: arch))
            }
        }

        // 2. Permanent Oracle archive fallbacks (both .dmg and .tar.gz — never purged)
        let fallbackStrings = [
            "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.4.4-macos14-\(arch).dmg",
            "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.4.3-macos14-\(arch).dmg",
            "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.4.0-macos14-\(arch).dmg",
            "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.0.40-macos14-\(arch).tar.gz",
            "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.0.36-macos14-\(arch).tar.gz",
            "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.0.40-macos14-\(arch).dmg"
        ]
        for raw in fallbackStrings {
            if let u = URL(string: raw), !urls.contains(u) {
                urls.append(u)
            }
        }

        return urls
    }

    func installPortableMySQL(onProgress: @escaping @Sendable (Double, String) -> Void) async throws {
        try layout.ensureDirectories()
        let fm = FileManager.default

        onProgress(0.03, "Finding latest MySQL Community Server for macOS…")
        let candidateURLs = await resolveMySQLDownloadCandidates()

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("airamp-mysql-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        var downloadedFile: URL?
        var lastErr = "No download mirror returned a valid archive."

        for url in candidateURLs {
            let filename = url.lastPathComponent
            let destFile = tmpDir.appendingPathComponent(filename)
            onProgress(0.06, "Downloading \(filename)…")
            do {
                let delegate = DBDownloadDelegate { frac in
                    onProgress(0.06 + frac * 0.72, "Downloading \(filename) (\(Int(frac * 100))%)…")
                }
                let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }

                var req = URLRequest(url: url)
                req.setValue("Mozilla/5.0 (Macintosh; Mac OS X) AirAMP/1.0", forHTTPHeaderField: "User-Agent")

                let (tempFile, resp) = try await session.download(for: req)
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                    lastErr = "HTTP \(code) from \(url.host ?? "mysql.com")"
                    continue
                }
                // Guard against tiny HTML error pages
                let size = (try? fm.attributesOfItem(atPath: tempFile.path)[.size] as? Int64) ?? 0
                guard size > 5_000_000 else {
                    lastErr = "Received unexpected small file (\(size) bytes) for \(filename)"
                    continue
                }

                if fm.fileExists(atPath: destFile.path) { try fm.removeItem(at: destFile) }
                try fm.moveItem(at: tempFile, to: destFile)
                downloadedFile = destFile
                break
            } catch {
                lastErr = error.localizedDescription
            }
        }

        guard let downloadedFile else {
            throw DatabaseManagerError.downloadFailed("Could not download MySQL Community Server (\(lastErr)).")
        }

        let extractedRoot: URL
        if downloadedFile.pathExtension.lowercased() == "dmg" {
            extractedRoot = try await extractMySQLFromDMG(dmgURL: downloadedFile, tmpDir: tmpDir, onProgress: onProgress)
        } else {
            onProgress(0.84, "Extracting MySQL archive…")
            let extractDir = tmpDir.appendingPathComponent("extract", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let tar = try await ProcessRunner.run(
                executable: "/usr/bin/tar",
                arguments: ["-xzf", downloadedFile.path, "-C", extractDir.path]
            )
            guard tar.succeeded else {
                throw DatabaseManagerError.downloadFailed("Extraction failed: \(tar.stderr)")
            }
            guard let found = findMySQLRoot(inside: extractDir) else {
                throw DatabaseManagerError.downloadFailed("Could not locate mysqld inside extracted archive.")
            }
            extractedRoot = found
        }

        onProgress(0.95, "Finalizing MySQL installation…")
        if fm.fileExists(atPath: layout.dbBinDir.path) {
            try fm.removeItem(at: layout.dbBinDir)
        }
        try fm.moveItem(at: extractedRoot, to: layout.dbBinDir)

        _ = try? await ProcessRunner.run(
            executable: "/usr/bin/xattr",
            arguments: ["-dr", "com.apple.quarantine", layout.dbBinDir.path]
        )

        onProgress(1.0, "MySQL Community Server installed!")
        layout.appendAppLog("Installed portable MySQL Community Server (\(downloadedFile.lastPathComponent)) to \(layout.dbBinDir.path)")
    }

    private func extractMySQLFromDMG(
        dmgURL: URL,
        tmpDir: URL,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> URL {
        let fm = FileManager.default
        let mountDir = tmpDir.appendingPathComponent("mnt", isDirectory: true)
        let expandedDir = tmpDir.appendingPathComponent("pkg-expanded", isDirectory: true)
        try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)

        onProgress(0.81, "Mounting MySQL disk image…")
        let attach = try await ProcessRunner.run(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", dmgURL.path, "-nobrowse", "-readonly", "-quiet", "-mountpoint", mountDir.path]
        )
        guard attach.succeeded else {
            throw DatabaseManagerError.downloadFailed("Failed to mount DMG: \(attach.stderr)")
        }

        // Always detach DMG when done
        func detachDMG() async {
            _ = try? await ProcessRunner.run(
                executable: "/usr/bin/hdiutil",
                arguments: ["detach", mountDir.path, "-force", "-quiet"]
            )
        }

        guard let pkgURL = (try? fm.contentsOfDirectory(at: mountDir, includingPropertiesForKeys: nil))?
            .first(where: { $0.pathExtension.lowercased() == "pkg" }) else {
            await detachDMG()
            throw DatabaseManagerError.downloadFailed("No installer package (.pkg) found inside DMG.")
        }

        onProgress(0.87, "Extracting MySQL binaries (no admin required)…")
        let expand = try await ProcessRunner.run(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--expand-full", pkgURL.path, expandedDir.path]
        )
        await detachDMG()

        guard expand.succeeded else {
            throw DatabaseManagerError.downloadFailed("Package extraction failed: \(expand.stderr)")
        }

        guard let mysqlRoot = findMySQLRoot(inside: expandedDir) else {
            throw DatabaseManagerError.downloadFailed("Could not locate mysqld inside MySQL installer package.")
        }
        return mysqlRoot
    }

    private func findMySQLRoot(inside directory: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent == "mysqld" && fileURL.deletingLastPathComponent().lastPathComponent == "bin" {
                return fileURL.deletingLastPathComponent().deletingLastPathComponent()
            }
        }
        return nil
    }
}

private final class DBDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Double) -> Void
    init(onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
