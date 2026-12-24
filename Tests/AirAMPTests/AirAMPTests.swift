import Foundation
import Testing
@testable import AirAMP

@Suite("AirAMP Core Tests")
struct AirAMPTests {
    private func makeTempLayout() throws -> (URL, DirectoryLayout) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirAMPTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let layout = DirectoryLayout(baseDir: dir)
        try layout.ensureDirectories()
        return (dir, layout)
    }

    @Test("Parses dl.static-php.dev HTML index accurately")
    func parseStaticPHPIndexHTML() throws {
        let html = """
        <html><body>
        <a href="php-8.4.8-cli-macos-aarch64.tar.gz">php-8.4.8-cli-macos-aarch64.tar.gz</a>
        <a href="php-8.4.8-fpm-macos-aarch64.tar.gz">php-8.4.8-fpm-macos-aarch64.tar.gz</a>
        <a href="php-8.4.12-cli-macos-aarch64.tar.gz">php-8.4.12-cli-macos-aarch64.tar.gz</a>
        <a href="php-8.4.12-fpm-macos-aarch64.tar.gz">php-8.4.12-fpm-macos-aarch64.tar.gz</a>
        <a href="php-8.3.17-fpm-macos-aarch64.tar.gz">php-8.3.17-fpm-macos-aarch64.tar.gz</a>
        <a href="php-8.5.1-cli-macos-x86_64.tar.gz">php-8.5.1-cli-macos-x86_64.tar.gz</a>
        <a href="php-7.4.33-cli-macos-aarch64.tar.gz">php-7.4.33-cli-macos-aarch64.tar.gz</a>
        </body></html>
        """
        let baseURL = URL(string: "https://dl.static-php.dev/static-php-cli/bulk/")!
        let parsed = PHPManager.parseStaticPHPIndexHTML(html, baseURL: baseURL, channel: "bulk", arch: "aarch64")

        #expect(parsed.map(\.version) == ["8.4.12", "8.4.8", "8.3.17", "7.4.33"])
        #expect(parsed[0].supportsCLI)
        #expect(parsed[0].supportsFPM)
        #expect(!parsed[2].supportsCLI)
        #expect(parsed[2].supportsFPM)
        #expect(parsed[3].supportsCLI)
        #expect(!parsed[3].supportsFPM)
    }

    @Test("php.ini parser round-trip preserves comments and custom directives")
    func phpIniParserRoundTrip() {
        let original = """
        ; Custom comment
        [PHP]
        memory_limit = 256M
        upload_max_filesize = 32M
        display_errors = Off
        xdebug.mode = debug
        """

        var parsed = PHPIniParser.parse(original)
        #expect(parsed.memoryLimit == "256M")
        #expect(parsed.uploadMaxFilesize == "32M")
        #expect(parsed.displayErrors == false)

        parsed.memoryLimit = "1024M"
        parsed.displayErrors = true
        parsed.maxExecutionTime = "300"

        let updated = PHPIniParser.apply(parsed, to: original)
        #expect(updated.contains("; Custom comment"))
        #expect(updated.contains("xdebug.mode = debug"))
        #expect(updated.contains("memory_limit = 1024M"))
        #expect(updated.contains("display_errors = On"))
        #expect(updated.contains("max_execution_time = 300"))
    }

    @Test("HostsFileManager manages # BEGIN AirAMP block without touching other entries")
    func hostsFileManagerRoundTrip() {
        let existing = """
        ##
        # Host Database
        ##
        127.0.0.1\tlocalhost
        ::1             localhost
        """

        let withHosts = HostsFileManager.updatedHostsContent(
            existing: existing,
            hostnames: ["shop.test", "blog.local", "shop.test"]
        )
        #expect(withHosts.contains("# BEGIN AirAMP"))
        #expect(withHosts.contains("127.0.0.1\tblog.local"))
        #expect(withHosts.contains("127.0.0.1\tshop.test"))
        #expect(withHosts.contains("# END AirAMP"))

        let site1 = VirtualHost(name: "Shop", serverName: "shop.test", documentRoot: "/tmp")
        let site2 = VirtualHost(name: "Local", serverName: "localhost", documentRoot: "/tmp")
        let site3 = VirtualHost(name: "API", serverName: "api.test", documentRoot: "/tmp")
        let missing = HostsFileManager.missingHostnames(from: [site1, site2, site3], hostsContent: withHosts)
        #expect(missing == ["api.test"])

        let cleared = HostsFileManager.updatedHostsContent(existing: withHosts, hostnames: [])
        #expect(!cleared.contains("# BEGIN AirAMP"))
        #expect(cleared.contains("127.0.0.1\tlocalhost"))
    }

    @Test("AppConfig persistence and WebStart scaffolding")
    func appConfigAndScaffolding() throws {
        let (dir, layout) = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: dir) }

        var config = AppConfig.makeDefault(documentRoot: layout.defaultHtdocs.path)
        config.httpPort = 8890
        config.virtualHosts = [
            VirtualHost(
                name: "Demo",
                serverName: "demo.test",
                documentRoot: layout.defaultHtdocs.path,
                phpVersionID: "managed-8.4.8",
                enableSSL: true
            )
        ]

        let data = try JSONEncoder().encode(config)
        try data.write(to: layout.configFile)

        let reloaded = AppState.loadConfig(layout: layout)
        #expect(reloaded == config)

        try layout.scaffoldDefaultFiles(config: config)
        #expect(FileManager.default.fileExists(atPath: layout.defaultHtdocs.appendingPathComponent("index.php").path))
        #expect(FileManager.default.fileExists(atPath: layout.webStartDir.appendingPathComponent("index.php").path))
        #expect(FileManager.default.fileExists(atPath: layout.webStartDir.appendingPathComponent("phpinfo.php").path))
        #expect(FileManager.default.fileExists(atPath: layout.dbRedirectFile.path))
    }

    @Test("Generated Apache httpd.conf with multi-PHP and SSL passes real /usr/sbin/httpd -t")
    func generatedApacheConfigPassesRealHttpdSyntaxCheck() async throws {
        let (dir, layout) = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: dir) }

        let php84 = InstalledPHPVersion(
            id: "managed-8.4.8",
            version: "8.4.8",
            minorVersion: "8.4",
            cliPath: "/tmp/php84",
            fpmPath: "/tmp/php-fpm84",
            source: .managed,
            installDirectory: "/tmp",
            customLabel: nil
        )
        let php74 = InstalledPHPVersion(
            id: "managed-7.4.33",
            version: "7.4.33",
            minorVersion: "7.4",
            cliPath: "/tmp/php74",
            fpmPath: nil,
            source: .managed,
            installDirectory: "/tmp",
            customLabel: nil
        )

        var config = AppConfig.makeDefault(documentRoot: layout.defaultHtdocs.path)
        config.httpPort = 18888
        config.httpsPort = 18443
        config.enableSSL = true
        config.activePHPVersionID = php84.id
        config.virtualHosts = [
            VirtualHost(
                name: "Modern App",
                serverName: "modern.test",
                documentRoot: layout.defaultHtdocs.path,
                phpVersionID: php84.id,
                enableSSL: true
            ),
            VirtualHost(
                name: "Legacy App",
                serverName: "legacy.test",
                documentRoot: layout.defaultHtdocs.path,
                phpVersionID: php74.id,
                customPort: 18081,
                enableSSL: false
            )
        ]

        try layout.scaffoldDefaultFiles(config: config)

        let apache = ApacheManager(layout: layout, phpManager: PHPManager(layout: layout))
        try await apache.ensureSSLCertificate(config: config)
        #expect(FileManager.default.fileExists(atPath: layout.sslCertFile.path))
        #expect(FileManager.default.fileExists(atPath: layout.sslKeyFile.path))

        let conf = ApacheManager.generateHttpdConfig(
            config: config,
            layout: layout,
            defaultPHP: php84,
            phpByID: [php84.id: php84, php74.id: php74],
            fpmSocketByVersionID: [php84.id: layout.phpFPMSocket(forVersionID: php84.id).path],
            cliFallbackPortByHostKey: [config.virtualHosts[1].id.uuidString: 19100],
            sslEnabled: true
        )
        try conf.write(to: layout.httpdConf, atomically: true, encoding: .utf8)

        let syntax = try await ProcessRunner.run(
            executable: ApacheManager.httpdBinary,
            arguments: ["-t", "-f", layout.httpdConf.path]
        )
        #expect(
            syntax.succeeded,
            "Expected macOS /usr/sbin/httpd -t to pass. stderr: \(syntax.stderr) stdout: \(syntax.stdout)"
        )

        // Also verify static bundled httpd config omits LoadModule lines cleanly
        let staticConf = ApacheManager.generateHttpdConfig(
            config: config,
            layout: layout,
            defaultPHP: php84,
            phpByID: [php84.id: php84, php74.id: php74],
            fpmSocketByVersionID: [php84.id: layout.phpFPMSocket(forVersionID: php84.id).path],
            cliFallbackPortByHostKey: [config.virtualHosts[1].id.uuidString: 19100],
            sslEnabled: true,
            loadDynamicModules: false
        )
        #expect(!staticConf.contains("LoadModule "))
        #expect(staticConf.contains("Alias /phpMyAdmin"))
        #expect(staticConf.contains("Alias /phpmyadmin"))
        #expect(staticConf.contains("SSLSessionCache"))
        #expect(staticConf.contains("AllowOverride All"))
    }

    @Test("Parses MySQL macOS DMG and TAR download URLs preferring 8.4 LTS")
    func parseMySQLDownloadFilenames() {
        let html = """
        <a href="/downloads/file/?id=1">mysql-9.1.0-macos15-arm64.dmg</a>
        <a href="/downloads/file/?id=2">mysql-8.4.13-macos14-arm64.dmg</a>
        <a href="/downloads/file/?id=3">mysql-8.4.4-macos14-arm64.dmg</a>
        <a href="/downloads/file/?id=4">mysql-8.4.13-macos14-x86_64.dmg</a>
        """
        let urls = DatabaseManager.parseMySQLDownloadFilenames(html, arch: "arm64")
        #expect(urls.first?.absoluteString == "https://cdn.mysql.com/Downloads/MySQL-8.4/mysql-8.4.13-macos14-arm64.dmg")
        #expect(urls.contains { $0.absoluteString == "https://downloads.mysql.com/archives/get/p/23/file/mysql-8.4.13-macos14-arm64.dmg" })
        #expect(!urls.contains { $0.absoluteString.contains("x86_64") })
    }

    @Test("Detects latest patch update within the same PHP minor branch")
    func detectsLatestPHPPatchUpdate() {
        let installed85 = InstalledPHPVersion(
            id: "managed-8.5.14",
            version: "8.5.14",
            minorVersion: "8.5",
            cliPath: "/tmp/php",
            fpmPath: "/tmp/php-fpm",
            source: .managed,
            installDirectory: "/tmp/8.5.14",
            customLabel: nil
        )
        let catalog = [
            RemotePHPVersion(id: "8.6.0-bulk", version: "8.6.0", minorVersion: "8.6", channel: "bulk", cliURL: nil, fpmURL: nil),
            RemotePHPVersion(id: "8.5.16-bulk", version: "8.5.16", minorVersion: "8.5", channel: "bulk", cliURL: nil, fpmURL: nil),
            RemotePHPVersion(id: "8.5.15-bulk", version: "8.5.15", minorVersion: "8.5", channel: "bulk", cliURL: nil, fpmURL: nil),
            RemotePHPVersion(id: "8.5.14-bulk", version: "8.5.14", minorVersion: "8.5", channel: "bulk", cliURL: nil, fpmURL: nil)
        ]

        let update = PHPManager.latestPatchUpdate(for: installed85, in: catalog)
        #expect(update?.version == "8.5.16")

        let alreadyLatest = InstalledPHPVersion(
            id: "managed-8.5.16",
            version: "8.5.16",
            minorVersion: "8.5",
            cliPath: "/tmp/php",
            fpmPath: "/tmp/php-fpm",
            source: .managed,
            installDirectory: "/tmp/8.5.16",
            customLabel: nil
        )
        #expect(PHPManager.latestPatchUpdate(for: alreadyLatest, in: catalog) == nil)
    }
}
