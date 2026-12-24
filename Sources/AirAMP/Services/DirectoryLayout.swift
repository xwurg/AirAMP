import Foundation

struct DirectoryLayout: Sendable {
    let baseDir: URL

    init(baseDir: URL? = nil) {
        if let baseDir {
            self.baseDir = baseDir
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.baseDir = appSupport.appendingPathComponent("AirAMP", isDirectory: true)
        }
    }

    var configFile: URL { baseDir.appendingPathComponent("config.json") }
    var defaultHtdocs: URL { baseDir.appendingPathComponent("htdocs", isDirectory: true) }
    var webStartDir: URL { baseDir.appendingPathComponent("webstart", isDirectory: true) }
    var managedPHPDir: URL { baseDir.appendingPathComponent("php", isDirectory: true) }
    var iniDir: URL { baseDir.appendingPathComponent("ini", isDirectory: true) }
    var confDir: URL { baseDir.appendingPathComponent("conf", isDirectory: true) }
    var sslDir: URL { baseDir.appendingPathComponent("ssl", isDirectory: true) }
    var runDir: URL { baseDir.appendingPathComponent("run", isDirectory: true) }
    var logsDir: URL { baseDir.appendingPathComponent("logs", isDirectory: true) }
    var dbDir: URL { baseDir.appendingPathComponent("db", isDirectory: true) }
    var dbBinDir: URL { dbDir.appendingPathComponent("bin", isDirectory: true) }
    var dbDataDir: URL { dbDir.appendingPathComponent("data", isDirectory: true) }

    var httpdConf: URL { confDir.appendingPathComponent("httpd.conf") }
    var httpdPidFile: URL { runDir.appendingPathComponent("httpd.pid") }
    var mysqlConf: URL { confDir.appendingPathComponent("my.cnf") }
    var mysqlPidFile: URL { runDir.appendingPathComponent("mysql.pid") }
    var mysqlSocketFile: URL { runDir.appendingPathComponent("mysql.sock") }

    var sslCertFile: URL { sslDir.appendingPathComponent("airamp.crt") }
    var sslKeyFile: URL { sslDir.appendingPathComponent("airamp.key") }

    var appLogFile: URL { logsDir.appendingPathComponent("app.log") }
    var apacheErrorLogFile: URL { logsDir.appendingPathComponent("apache_error.log") }
    var apacheAccessLogFile: URL { logsDir.appendingPathComponent("apache_access.log") }
    var phpErrorLogFile: URL { logsDir.appendingPathComponent("php_error.log") }
    var databaseLogFile: URL { logsDir.appendingPathComponent("database.log") }

    var phpMyAdminDir: URL { webStartDir.appendingPathComponent("phpmyadmin", isDirectory: true) }
    var phpMyAdminTempDir: URL { runDir.appendingPathComponent("phpmyadmin-tmp", isDirectory: true) }
    var phpMyAdminConfigFile: URL { phpMyAdminDir.appendingPathComponent("config.inc.php") }
    var dbRedirectFile: URL { webStartDir.appendingPathComponent("db.php") }

    func logFile(for source: LogSource) -> URL {
        switch source {
        case .app: return appLogFile
        case .apacheError: return apacheErrorLogFile
        case .apacheAccess: return apacheAccessLogFile
        case .phpError: return phpErrorLogFile
        case .database: return databaseLogFile
        }
    }

    func phpIniFile(forVersionID id: String) -> URL {
        let safe = id.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return iniDir.appendingPathComponent("php-\(safe).ini")
    }

    func phpFPMSocket(forVersionID id: String) -> URL {
        // Keep Unix socket path short (< 104 bytes on macOS)
        let hash = Self.shortHash(id)
        return URL(fileURLWithPath: "/tmp/airamp-fpm-\(hash).sock")
    }

    func phpFPMPidFile(forVersionID id: String) -> URL {
        let safe = id.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return runDir.appendingPathComponent("php-fpm-\(safe).pid")
    }

    func phpFPMConfFile(forVersionID id: String) -> URL {
        let safe = id.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return confDir.appendingPathComponent("php-fpm-\(safe).conf")
    }

    static func shortHash(_ input: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(format: "%08llx", hash & 0xFFFFFFFF)
    }

    func ensureDirectories() throws {
        let fm = FileManager.default
        let dirs = [
            baseDir, defaultHtdocs, webStartDir, managedPHPDir,
            iniDir, confDir, sslDir, runDir, logsDir, dbDir, dbBinDir, dbDataDir
        ]
        for dir in dirs {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Touch log files so Log Viewer never errors
        for source in LogSource.allCases {
            let file = logFile(for: source)
            if !fm.fileExists(atPath: file.path) {
                fm.createFile(atPath: file.path, contents: Data())
            }
        }
    }

    func scaffoldDefaultFiles(config: AppConfig) throws {
        try ensureDirectories()
        let fm = FileManager.default

        // 1. Starter index.php in default htdocs only if directory is completely empty
        let htdocsContents = (try? fm.contentsOfDirectory(atPath: defaultHtdocs.path)) ?? []
        if htdocsContents.isEmpty {
            let welcomePath = defaultHtdocs.appendingPathComponent("index.php")
            try Self.welcomeIndexPHP.write(to: welcomePath, atomically: true, encoding: .utf8)
        }

        // 2. Always keep WebStart dashboard up-to-date in /_airamp/
        let webStartIndex = webStartDir.appendingPathComponent("index.php")
        try Self.webStartIndexPHP(config: config, layout: self).write(to: webStartIndex, atomically: true, encoding: .utf8)

        let phpInfoFile = webStartDir.appendingPathComponent("phpinfo.php")
        try "<?php\nphpinfo();\n".write(to: phpInfoFile, atomically: true, encoding: .utf8)

        // 3. phpMyAdmin launcher & synced config.inc.php
        try Self.dbLauncherPHP(config: config).write(to: dbRedirectFile, atomically: true, encoding: .utf8)
        if fm.fileExists(atPath: phpMyAdminDir.appendingPathComponent("index.php").path) {
            try writePhpMyAdminConfig(config: config)
        }
    }

    func writePhpMyAdminConfig(config: AppConfig) throws {
        try FileManager.default.createDirectory(at: phpMyAdminTempDir, withIntermediateDirectories: true)
        let escapedPass = config.mysqlRootPassword
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let escapedTmp = phpMyAdminTempDir.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let secret = Self.shortHash(baseDir.path) + Self.shortHash("airamp-pma") + Self.shortHash("blowfish-key") + Self.shortHash("local-dev")
        let hasBootstrapTheme = FileManager.default.fileExists(
            atPath: phpMyAdminDir.appendingPathComponent("themes/bootstrap").path
        )
        let themeLine = hasBootstrapTheme ? "$cfg['ThemeDefault'] = 'bootstrap';" : ""

        let content = """
        <?php
        declare(strict_types=1);
        // Generated automatically by AirAMP
        error_reporting(E_ALL & ~E_DEPRECATED & ~E_USER_DEPRECATED);

        $cfg['blowfish_secret'] = '\(secret)';
        $cfg['TempDir'] = '\(escapedTmp)';
        $cfg['SendErrorReports'] = 'never';
        $cfg['VersionCheck'] = false;
        \(themeLine)

        $i = 1;
        $cfg['Servers'][$i]['auth_type'] = 'config';
        $cfg['Servers'][$i]['host'] = '127.0.0.1';
        $cfg['Servers'][$i]['port'] = '\(config.mysqlPort)';
        $cfg['Servers'][$i]['connect_type'] = 'tcp';
        $cfg['Servers'][$i]['compress'] = false;
        $cfg['Servers'][$i]['user'] = 'root';
        $cfg['Servers'][$i]['password'] = '\(escapedPass)';
        $cfg['Servers'][$i]['AllowNoPassword'] = true;
        $cfg['Servers'][$i]['verbose'] = 'AirAMP Local MySQL';
        """
        try content.write(to: phpMyAdminConfigFile, atomically: true, encoding: .utf8)
        try patchPhpMyAdminForPdoMysql()
    }

    func patchPhpMyAdminForPdoMysql() throws {
        let fm = FileManager.default
        let dbalDir = phpMyAdminDir.appendingPathComponent("libraries/classes/Dbal", isDirectory: true)
        guard fm.fileExists(atPath: dbalDir.path) else { return }

        // 1. Write PDO-backed DbiExtension & ResultInterface driver for StaticPHP builds (which include pdo_mysql)
        let driverFile = dbalDir.appendingPathComponent("DbiPdoMysql.php")
        try Self.phpMyAdminPdoDriverPHP.write(to: driverFile, atomically: true, encoding: .utf8)

        // 2. Patch DatabaseInterface::load() idempotently to fall back to DbiPdoMysql when mysqli isn't loaded
        let dbiFile = phpMyAdminDir.appendingPathComponent("libraries/classes/DatabaseInterface.php")
        if fm.fileExists(atPath: dbiFile.path),
           var source = try? String(contentsOf: dbiFile, encoding: .utf8),
           !source.contains("DbiPdoMysql") {
            let target = "if (! Util::checkDbExtension('mysqli')) {"
            let replacement = """
            if (! Util::checkDbExtension('mysqli') && extension_loaded('pdo_mysql')) {
                require_once __DIR__ . '/Dbal/DbiPdoMysql.php';
                return new self(new \\PhpMyAdmin\\Dbal\\DbiPdoMysql());
            }

            if (! Util::checkDbExtension('mysqli')) {
            """
            if source.contains(target) {
                source = source.replacingOccurrences(of: target, with: replacement)
                try source.write(to: dbiFile, atomically: true, encoding: .utf8)
            }
        }

        // 3. Patch Common.php mysqlnd warning check idempotently when pdo_mysql + mysqlnd are present
        let commonFile = phpMyAdminDir.appendingPathComponent("libraries/classes/Common.php")
        if fm.fileExists(atPath: commonFile.path),
           var commonSrc = try? String(contentsOf: commonFile, encoding: .utf8),
           !commonSrc.contains("extension_loaded('mysqlnd')") {
            let target = "if (! function_exists('mysqli_stmt_get_result')) {"
            let replacement = "if (! function_exists('mysqli_stmt_get_result') && ! extension_loaded('mysqlnd')) {"
            if commonSrc.contains(target) {
                commonSrc = commonSrc.replacingOccurrences(of: target, with: replacement)
                try commonSrc.write(to: commonFile, atomically: true, encoding: .utf8)
            }
        }
    }

    func appendAppLog(_ message: String) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: appLogFile.path) {
            try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: appLogFile.path, contents: data)
            return
        }
        if let handle = try? FileHandle(forWritingTo: appLogFile) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }

    // MARK: - Embedded WebStart Templates

    private static let airampLogoSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" width="44" height="44" aria-hidden="true">
      <defs>
        <linearGradient id="bg" x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stop-color="#248ffa"/>
          <stop offset="52%" stop-color="#4742db"/>
          <stop offset="100%" stop-color="#1f1f57"/>
        </linearGradient>
        <radialGradient id="glow" cx="50%" cy="38%" r="55%">
          <stop offset="0%" stop-color="#6bdcff" stop-opacity="0.45"/>
          <stop offset="100%" stop-color="#6bdcff" stop-opacity="0"/>
        </radialGradient>
        <linearGradient id="p1" x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stop-color="#7af2f5" stop-opacity="0.6"/>
          <stop offset="100%" stop-color="#75b3ff" stop-opacity="0.28"/>
        </linearGradient>
        <linearGradient id="p2" x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stop-color="#f0f5ff" stop-opacity="0.8"/>
          <stop offset="100%" stop-color="#b8d6ff" stop-opacity="0.46"/>
        </linearGradient>
        <linearGradient id="p3" x1="0%" y1="0%" x2="0%" y2="100%">
          <stop offset="0%" stop-color="#ffffff" stop-opacity="0.98"/>
          <stop offset="100%" stop-color="#e0f2ff" stop-opacity="0.76"/>
        </linearGradient>
      </defs>
      <rect x="4" y="4" width="112" height="112" rx="28" fill="url(#bg)"/>
      <rect x="4" y="4" width="112" height="112" rx="28" fill="url(#glow)"/>
      <path d="M60 64 L96 80 L60 96 L24 80 Z" fill="url(#p1)" stroke="#ffffff" stroke-opacity="0.55" stroke-width="1.6" stroke-linejoin="round"/>
      <path d="M60 47 L96 63 L60 79 L24 63 Z" fill="url(#p2)" stroke="#ffffff" stroke-opacity="0.78" stroke-width="1.6" stroke-linejoin="round"/>
      <path d="M60 30 L96 46 L60 62 L24 46 Z" fill="url(#p3)" stroke="#ffffff" stroke-opacity="0.96" stroke-width="1.7" stroke-linejoin="round"/>
      <rect x="4.8" y="4.8" width="110.4" height="110.4" rx="27.2" fill="none" stroke="#ffffff" stroke-opacity="0.32" stroke-width="1.5"/>
    </svg>
    """

    private static let faviconDataURI = "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 120 120'%3E%3Cdefs%3E%3ClinearGradient id='g' x1='0%25' y1='0%25' x2='100%25' y2='100%25'%3E%3Cstop offset='0%25' stop-color='%23248ffa'/%3E%3Cstop offset='55%25' stop-color='%234742db'/%3E%3Cstop offset='100%25' stop-color='%231f1f57'/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect x='4' y='4' width='112' height='112' rx='28' fill='url(%23g)'/%3E%3Cpath d='M60 64 L96 80 L60 96 L24 80 Z' fill='%237af2f5' fill-opacity='.52' stroke='%23fff' stroke-opacity='.55' stroke-width='2'/%3E%3Cpath d='M60 47 L96 63 L60 79 L24 63 Z' fill='%23eef5ff' fill-opacity='.74' stroke='%23fff' stroke-opacity='.78' stroke-width='2'/%3E%3Cpath d='M60 30 L96 46 L60 62 L24 46 Z' fill='%23fff' fill-opacity='.96' stroke='%23fff' stroke-width='2'/%3E%3C/svg%3E"

    private static let welcomeIndexPHP = """
    <?php
    $phpVersion = phpversion();
    $sapi = php_sapi_name();
    $server = $_SERVER['SERVER_SOFTWARE'] ?? 'Apache';
    $extensions = get_loaded_extensions();
    sort($extensions, SORT_NATURAL | SORT_FLAG_CASE);
    ?>
    <!DOCTYPE html>
    <html lang="en">
    <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>AirAMP — Ready</title>
        <link rel="icon" href="\(faviconDataURI)">
        <style>
            :root {
                color-scheme: light dark;
                --bg: #eef2f8;
                --surface: rgba(255, 255, 255, 0.68);
                --border: rgba(255, 255, 255, 0.78);
                --border-subtle: rgba(15, 23, 42, 0.08);
                --text: #111827;
                --muted: #64748b;
                --pill-bg: rgba(15, 23, 42, 0.055);
                --shadow: 0 24px 60px rgba(30, 58, 138, 0.08), 0 1px 0 rgba(255,255,255,0.8) inset;
            }
            @media (prefers-color-scheme: dark) {
                :root {
                    --bg: #0c0f17;
                    --surface: rgba(26, 31, 44, 0.62);
                    --border: rgba(255, 255, 255, 0.14);
                    --border-subtle: rgba(255, 255, 255, 0.08);
                    --text: #f3f6fc;
                    --muted: #94a3b8;
                    --pill-bg: rgba(255, 255, 255, 0.08);
                    --shadow: 0 28px 70px rgba(0, 0, 0, 0.45), 0 1px 0 rgba(255,255,255,0.12) inset;
                }
            }
            * { box-sizing: border-box; }
            body {
                font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", system-ui, sans-serif;
                margin: 0; min-height: 100vh; padding: 56px 24px;
                background:
                    radial-gradient(680px circle at 15% 10%, rgba(56, 189, 248, 0.18), transparent 60%),
                    radial-gradient(620px circle at 88% 18%, rgba(99, 102, 241, 0.16), transparent 60%),
                    radial-gradient(520px circle at 50% 95%, rgba(52, 211, 153, 0.14), transparent 60%),
                    var(--bg);
                color: var(--text);
                display: flex; align-items: center; justify-content: center;
            }
            .card {
                width: 100%; max-width: 720px;
                background: var(--surface);
                backdrop-filter: blur(28px) saturate(180%);
                -webkit-backdrop-filter: blur(28px) saturate(180%);
                border: 1px solid var(--border);
                border-radius: 28px;
                padding: 36px;
                box-shadow: var(--shadow);
            }
            .brand { display: flex; align-items: center; gap: 14px; margin-bottom: 18px; }
            .brand svg { width: 46px; height: 46px; filter: drop-shadow(0 8px 18px rgba(71, 66, 219, 0.28)); flex-shrink: 0; }
            h1 { margin: 0; font-size: 28px; font-weight: 650; letter-spacing: -0.025em; }
            .sub { margin: 4px 0 0; color: var(--muted); font-size: 15px; line-height: 1.5; }
            .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; margin: 26px 0; }
            .stat {
                padding: 15px 18px; border-radius: 18px;
                background: var(--pill-bg);
                border: 1px solid var(--border-subtle);
            }
            .stat .k { font-size: 11px; text-transform: uppercase; letter-spacing: 0.06em; color: var(--muted); font-weight: 600; }
            .stat .v { font-size: 19px; font-weight: 600; margin-top: 4px; letter-spacing: -0.01em; }
            .actions { display: flex; gap: 10px; flex-wrap: wrap; }
            a.btn {
                display: inline-flex; align-items: center; gap: 7px;
                padding: 10px 18px; border-radius: 999px;
                text-decoration: none; font-weight: 550; font-size: 14px;
                background: linear-gradient(135deg, #2563eb, #4f46e5); color: #fff;
                box-shadow: 0 8px 20px rgba(59, 130, 246, 0.28);
                transition: transform 0.16s ease, box-shadow 0.16s ease;
            }
            a.btn:hover { transform: translateY(-1px); }
            a.btn.ghost {
                background: var(--pill-bg); color: var(--text);
                border: 1px solid var(--border-subtle); box-shadow: none;
            }
        </style>
    </head>
    <body>
        <div class="card">
            <div class="brand">
                \(airampLogoSVG)
                <div>
                    <h1>Your AirAMP stack is live</h1>
                    <p class="sub">Drop your PHP or HTML files into this folder, or add unlimited virtual hosts inside AirAMP.</p>
                </div>
            </div>
            <div class="grid">
                <div class="stat"><div class="k">PHP Version</div><div class="v"><?= htmlspecialchars($phpVersion) ?></div></div>
                <div class="stat"><div class="k">Runtime SAPI</div><div class="v"><?= htmlspecialchars($sapi) ?></div></div>
                <div class="stat"><div class="k">Extensions</div><div class="v"><?= count($extensions) ?> loaded</div></div>
            </div>
            <div class="actions">
                <a class="btn" href="/_airamp/">Open WebStart Dashboard</a>
                <a class="btn ghost" href="/_airamp/phpinfo.php">phpinfo()</a>
                <a class="btn ghost" href="/_airamp/db.php">phpMyAdmin</a>
            </div>
        </div>
    </body>
    </html>
    """

    private static func webStartIndexPHP(config: AppConfig, layout: DirectoryLayout) -> String {
        let sitesJSON: String
        if let data = try? JSONEncoder().encode(config.virtualHosts),
           let str = String(data: data, encoding: .utf8) {
            sitesJSON = str.replacingOccurrences(of: "'", with: "\\'")
        } else {
            sitesJSON = "[]"
        }

        let escapedPassword = config.mysqlRootPassword.replacingOccurrences(of: "'", with: "\\'")
        let escapedSocket = layout.mysqlSocketFile.path.replacingOccurrences(of: "'", with: "\\'")
        let escapedDocRoot = config.documentRoot.replacingOccurrences(of: "'", with: "\\'")

        return """
        <?php
        $phpVersion = phpversion();
        $sapi = php_sapi_name();
        $iniPath = php_ini_loaded_file() ?: '(none)';
        $serverSoftware = explode(' ', $_SERVER['SERVER_SOFTWARE'] ?? 'Apache/2.4')[0];
        $extensions = get_loaded_extensions();
        sort($extensions, SORT_NATURAL | SORT_FLAG_CASE);
        $sites = json_decode('\(sitesJSON)', true) ?: [];
        $httpPort = \(config.httpPort);
        $httpsPort = \(config.httpsPort);
        $mysqlPort = \(config.mysqlPort);
        $mysqlPassword = '\(escapedPassword)';
        $mysqlSocket = '\(escapedSocket)';
        $docRoot = '\(escapedDocRoot)';
        $hasPhpMyAdmin = file_exists(__DIR__ . '/phpmyadmin/index.php');

        // Live non-blocking probe to check if local MySQL/MariaDB is reachable
        $dbOnline = false;
        $probe = @fsockopen('127.0.0.1', $mysqlPort, $errno, $errstr, 0.25);
        if ($probe) {
            $dbOnline = true;
            fclose($probe);
        }

        $hour = (int) date('G');
        $greeting = $hour < 12 ? 'Good morning' : ($hour < 18 ? 'Good afternoon' : 'Good evening');
        $enabledSites = array_values(array_filter($sites, fn($s) => !empty($s['isEnabled'])));
        ?>
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>AirAMP · WebStart</title>
            <link rel="icon" href="\(faviconDataURI)">
            <style>
                :root {
                    color-scheme: light dark;
                    --bg: #eef2f8;
                    --surface: rgba(255, 255, 255, 0.66);
                    --surface-strong: rgba(255, 255, 255, 0.82);
                    --well: rgba(15, 23, 42, 0.045);
                    --border: rgba(255, 255, 255, 0.82);
                    --hairline: rgba(15, 23, 42, 0.08);
                    --text: #0f172a;
                    --muted: #64748b;
                    --accent: #2563eb;
                    --green: #16a34a;
                    --green-soft: rgba(22, 163, 74, 0.13);
                    --shadow: 0 18px 50px rgba(30, 58, 138, 0.06), 0 1px 0 rgba(255, 255, 255, 0.85) inset;
                    --glass-btn: rgba(255, 255, 255, 0.72);
                }
                @media (prefers-color-scheme: dark) {
                    :root {
                        --bg: #0b0e16;
                        --surface: rgba(24, 29, 42, 0.62);
                        --surface-strong: rgba(31, 38, 54, 0.78);
                        --well: rgba(255, 255, 255, 0.06);
                        --border: rgba(255, 255, 255, 0.13);
                        --hairline: rgba(255, 255, 255, 0.08);
                        --text: #f1f5f9;
                        --muted: #94a3b8;
                        --accent: #60a5fa;
                        --green: #4ade80;
                        --green-soft: rgba(74, 222, 128, 0.15);
                        --shadow: 0 24px 60px rgba(0, 0, 0, 0.42), 0 1px 0 rgba(255, 255, 255, 0.10) inset;
                        --glass-btn: rgba(255, 255, 255, 0.09);
                    }
                }
                * { box-sizing: border-box; }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", system-ui, sans-serif;
                    margin: 0; min-height: 100vh; padding: 40px 24px 72px;
                    color: var(--text);
                    background:
                        radial-gradient(760px circle at 12% 4%, rgba(56, 189, 248, 0.17), transparent 58%),
                        radial-gradient(680px circle at 92% 8%, rgba(99, 102, 241, 0.15), transparent 58%),
                        radial-gradient(640px circle at 50% 96%, rgba(52, 211, 153, 0.12), transparent 60%),
                        var(--bg);
                }
                .container { max-width: 980px; margin: 0 auto; }

                /* Open Aerial Hero */
                .hero {
                    display: flex; justify-content: space-between; align-items: center;
                    flex-wrap: wrap; gap: 20px; margin-bottom: 22px;
                }
                .hero-left { display: flex; align-items: center; gap: 16px; }
                .hero-left svg {
                    width: 52px; height: 52px; flex-shrink: 0;
                    filter: drop-shadow(0 10px 22px rgba(71, 66, 219, 0.28));
                }
                .eyebrow { font-size: 13px; color: var(--muted); font-weight: 500; margin-bottom: 2px; }
                h1 { margin: 0; font-size: 30px; font-weight: 680; letter-spacing: -0.03em; line-height: 1.1; }
                .status-stack { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
                .live-pill {
                    display: inline-flex; align-items: center; gap: 7px;
                    padding: 7px 14px; border-radius: 999px;
                    background: var(--surface-strong);
                    backdrop-filter: blur(20px); -webkit-backdrop-filter: blur(20px);
                    border: 1px solid var(--border);
                    font-size: 13px; font-weight: 600;
                    box-shadow: 0 6px 20px rgba(15, 23, 42, 0.05);
                }
                .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--green); box-shadow: 0 0 10px var(--green); }
                .dot.idle { background: var(--muted); box-shadow: none; opacity: 0.5; }

                /* Floating Quick Dock */
                .dock {
                    display: flex; gap: 9px; flex-wrap: wrap; margin-bottom: 26px;
                }
                .pill-btn {
                    display: inline-flex; align-items: center; gap: 7px;
                    padding: 9px 16px; border-radius: 999px;
                    text-decoration: none; font-size: 13.5px; font-weight: 550;
                    color: var(--text); cursor: pointer;
                    background: var(--glass-btn);
                    backdrop-filter: blur(20px) saturate(170%);
                    -webkit-backdrop-filter: blur(20px) saturate(170%);
                    border: 1px solid var(--border);
                    box-shadow: 0 6px 18px rgba(15, 23, 42, 0.05);
                    transition: transform 0.16s ease, background 0.16s ease, box-shadow 0.16s ease;
                    font-family: inherit;
                }
                .pill-btn:hover { transform: translateY(-1px); box-shadow: 0 10px 24px rgba(15, 23, 42, 0.09); }
                .pill-btn.primary {
                    background: linear-gradient(135deg, #2563eb, #4f46e5);
                    color: #fff; border-color: rgba(255,255,255,0.28);
                    box-shadow: 0 10px 24px rgba(59, 130, 246, 0.28);
                }
                .pill-btn svg { width: 15px; height: 15px; opacity: 0.85; }

                /* Aerial Frosted Cards */
                .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 18px; margin-bottom: 18px; }
                .card {
                    background: var(--surface);
                    backdrop-filter: blur(26px) saturate(180%);
                    -webkit-backdrop-filter: blur(26px) saturate(180%);
                    border: 1px solid var(--border);
                    border-radius: 24px;
                    padding: 22px 24px;
                    box-shadow: var(--shadow);
                }
                .card-head {
                    display: flex; justify-content: space-between; align-items: center;
                    gap: 12px; margin-bottom: 14px;
                }
                .card-title { margin: 0; font-size: 15px; font-weight: 650; letter-spacing: -0.01em; }
                .card-badge {
                    font-size: 11.5px; font-weight: 600; padding: 4px 10px;
                    border-radius: 999px; background: var(--well); color: var(--muted);
                }
                .card-badge.online { background: var(--green-soft); color: var(--green); }

                .kv {
                    display: flex; justify-content: space-between; align-items: center;
                    padding: 9px 0; border-bottom: 1px solid var(--hairline);
                    font-size: 13.5px; gap: 14px;
                }
                .kv:last-of-type { border-bottom: none; }
                .kv .k { color: var(--muted); flex-shrink: 0; }
                .kv .v {
                    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
                    font-size: 12.5px; background: var(--well);
                    padding: 4px 9px; border-radius: 8px;
                    max-width: 68%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
                    cursor: pointer; border: 1px solid transparent; transition: border-color 0.15s;
                }
                .kv .v:hover { border-color: var(--hairline); }

                .card-actions { display: flex; gap: 8px; flex-wrap: wrap; margin-top: 16px; }

                /* Sites */
                .site-row {
                    display: flex; justify-content: space-between; align-items: center;
                    padding: 13px 0; border-bottom: 1px solid var(--hairline);
                    gap: 16px; flex-wrap: wrap;
                }
                .site-row:last-child { border-bottom: none; padding-bottom: 2px; }
                .site-name { font-weight: 600; font-size: 14.5px; display: flex; align-items: center; gap: 8px; }
                .site-path { font-size: 12px; color: var(--muted); font-family: ui-monospace, Menlo, monospace; margin-top: 3px; word-break: break-all; }
                .site-chip {
                    font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 999px;
                    background: var(--green-soft); color: var(--green);
                }

                /* Extensions */
                .ext-search {
                    padding: 7px 13px; border-radius: 999px; border: 1px solid var(--hairline);
                    background: var(--well); color: var(--text); font-size: 13px;
                    outline: none; width: 210px; font-family: inherit;
                }
                .ext-search:focus { border-color: var(--accent); }
                .tags { display: flex; flex-wrap: wrap; gap: 7px; }
                .tag {
                    font-size: 12px; padding: 5px 11px; border-radius: 999px;
                    background: var(--well); color: var(--text);
                    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
                    border: 1px solid var(--hairline);
                }
                .tag.hidden { display: none; }

                /* Code snippet */
                details.snippet { margin-top: 14px; }
                details.snippet summary {
                    cursor: pointer; font-size: 12.5px; font-weight: 550; color: var(--muted);
                    user-select: none;
                }
                pre.code {
                    margin: 10px 0 0; padding: 12px 14px; border-radius: 14px;
                    background: var(--well); border: 1px solid var(--hairline);
                    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
                    font-size: 12px; overflow-x: auto; line-height: 1.5;
                }

                .toast {
                    position: fixed; bottom: 24px; left: 50%; transform: translateX(-50%) translateY(16px);
                    opacity: 0; pointer-events: none;
                    padding: 10px 18px; border-radius: 999px;
                    background: var(--surface-strong);
                    backdrop-filter: blur(22px); -webkit-backdrop-filter: blur(22px);
                    border: 1px solid var(--border); box-shadow: var(--shadow);
                    font-size: 13px; font-weight: 550;
                    transition: opacity 0.2s ease, transform 0.2s ease;
                }
                .toast.show { opacity: 1; transform: translateX(-50%) translateY(0); }

                footer {
                    text-align: center; margin-top: 28px; font-size: 12.5px; color: var(--muted);
                }
            </style>
        </head>
        <body>
        <div class="container">
            <header class="hero">
                <div class="hero-left">
                    \(airampLogoSVG)
                    <div>
                        <div class="eyebrow"><?= $greeting ?> · Local Development Stack</div>
                        <h1>AirAMP</h1>
                    </div>
                </div>
                <div class="status-stack">
                    <div class="live-pill"><span class="dot"></span>PHP <?= htmlspecialchars($phpVersion) ?></div>
                    <div class="live-pill"><span class="dot"></span><?= htmlspecialchars($serverSoftware) ?> :<?= $httpPort ?></div>
                    <div class="live-pill">
                        <span class="dot <?= $dbOnline ? '' : 'idle' ?>"></span>
                        DB <?= $dbOnline ? ":$mysqlPort" : 'Idle' ?>
                    </div>
                </div>
            </header>

            <nav class="dock">
                <a class="pill-btn primary" href="/">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/></svg>
                    Open Site
                </a>
                <a class="pill-btn" href="/_airamp/phpinfo.php">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><line x1="12" y1="16" x2="12" y2="12"/><line x1="12" y1="8" x2="12.01" y2="8"/></svg>
                    phpinfo()
                </a>
                <a class="pill-btn" href="<?= $hasPhpMyAdmin ? '/phpMyAdmin/' : '/_airamp/db.php' ?>">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M21 12c0 1.66-4 3-9 3s-9-1.34-9-3"/><path d="M3 5v14c0 1.66 4 3 9 3s9-1.34 9-3V5"/></svg>
                    <?= $hasPhpMyAdmin ? 'Open phpMyAdmin' : 'phpMyAdmin' ?>
                </a>
                <button class="pill-btn" type="button" onclick="copyEnv()">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>
                    Copy .env
                </button>
            </nav>

            <div class="grid">
                <section class="card">
                    <div class="card-head">
                        <h2 class="card-title">PHP Runtime</h2>
                        <span class="card-badge online"><?= htmlspecialchars($sapi) ?></span>
                    </div>
                    <div class="kv"><span class="k">Version</span><span class="v" title="Click to copy" onclick="copyText(this.textContent)"><?= htmlspecialchars($phpVersion) ?></span></div>
                    <div class="kv"><span class="k">Memory Limit</span><span class="v" title="Click to copy" onclick="copyText(this.textContent)"><?= htmlspecialchars(ini_get('memory_limit')) ?></span></div>
                    <div class="kv"><span class="k">Upload Max</span><span class="v" title="Click to copy" onclick="copyText(this.textContent)"><?= htmlspecialchars(ini_get('upload_max_filesize')) ?></span></div>
                    <div class="kv"><span class="k">Timezone</span><span class="v" title="Click to copy" onclick="copyText(this.textContent)"><?= htmlspecialchars(date_default_timezone_get()) ?></span></div>
                    <div class="kv"><span class="k">Loaded php.ini</span><span class="v" title="<?= htmlspecialchars($iniPath) ?> (click to copy)" onclick="copyText('<?= htmlspecialchars($iniPath, ENT_QUOTES) ?>')"><?= htmlspecialchars($iniPath) ?></span></div>
                </section>

                <section class="card">
                    <div class="card-head">
                        <h2 class="card-title">Database</h2>
                        <span class="card-badge <?= $dbOnline ? 'online' : '' ?>"><?= $dbOnline ? 'Running' : 'Stopped' ?></span>
                    </div>
                    <div class="kv"><span class="k">Host</span><span class="v" title="Click to copy" onclick="copyText('127.0.0.1')">127.0.0.1</span></div>
                    <div class="kv"><span class="k">Port</span><span class="v" title="Click to copy" onclick="copyText('<?= $mysqlPort ?>')"><?= $mysqlPort ?></span></div>
                    <div class="kv"><span class="k">Username</span><span class="v" title="Click to copy" onclick="copyText('root')">root</span></div>
                    <div class="kv"><span class="k">Password</span><span class="v" title="Click to copy" onclick="copyText('<?= htmlspecialchars($mysqlPassword, ENT_QUOTES) ?>')"><?= htmlspecialchars($mysqlPassword) ?></span></div>
                    <div class="kv"><span class="k">Unix Socket</span><span class="v" title="<?= htmlspecialchars($mysqlSocket) ?> (click to copy)" onclick="copyText('<?= htmlspecialchars($mysqlSocket, ENT_QUOTES) ?>')"><?= htmlspecialchars($mysqlSocket) ?></span></div>
                    <details class="snippet">
                        <summary>Quick PDO connection snippet</summary>
                        <pre class="code" onclick="copyText(this.textContent)" title="Click to copy">$pdo = new PDO(
          'mysql:host=127.0.0.1;port=<?= $mysqlPort ?>;charset=utf8mb4',
          'root',
          '<?= htmlspecialchars($mysqlPassword) ?>'
        );</pre>
                    </details>
                </section>
            </div>

            <section class="card" style="margin-bottom: 18px;">
                <div class="card-head">
                    <h2 class="card-title">Your Local Sites</h2>
                    <span class="card-badge"><?= count($enabledSites) + 1 ?> active</span>
                </div>
                <div class="site-row">
                    <div>
                        <div class="site-name">Default Host <span class="site-chip">localhost</span></div>
                        <div class="site-path"><?= htmlspecialchars($docRoot) ?></div>
                    </div>
                    <a class="pill-btn" href="http://localhost:<?= $httpPort ?>/">localhost:<?= $httpPort ?></a>
                </div>
                <?php foreach ($enabledSites as $site):
                    $port = !empty($site['customPort']) ? intval($site['customPort']) : $httpPort;
                    $host = !empty($site['serverName']) ? $site['serverName'] : 'localhost';
                    $ssl = !empty($site['enableSSL']);
                    $scheme = $ssl ? 'https' : 'http';
                    $effectivePort = $ssl && empty($site['customPort']) ? $httpsPort : $port;
                    $url = (($scheme === 'http' && $effectivePort === 80) || ($scheme === 'https' && $effectivePort === 443))
                        ? "{$scheme}://{$host}"
                        : "{$scheme}://{$host}:{$effectivePort}";
                ?>
                <div class="site-row">
                    <div>
                        <div class="site-name">
                            <?= htmlspecialchars($site['name']) ?>
                            <?php if ($ssl): ?><span class="site-chip">HTTPS</span><?php endif; ?>
                        </div>
                        <div class="site-path"><?= htmlspecialchars($site['documentRoot']) ?></div>
                    </div>
                    <a class="pill-btn" href="<?= htmlspecialchars($url) ?>" target="_blank"><?= htmlspecialchars(preg_replace('#^https?://#', '', $url)) ?></a>
                </div>
                <?php endforeach; ?>
            </section>

            <section class="card">
                <div class="card-head">
                    <h2 class="card-title">Loaded PHP Extensions <span style="color:var(--muted); font-weight:500;">(<?= count($extensions) ?>)</span></h2>
                    <input class="ext-search" type="search" placeholder="Filter extensions…" oninput="filterExts(this.value)">
                </div>
                <div class="tags" id="extList">
                    <?php foreach ($extensions as $ext): ?>
                        <span class="tag" data-ext="<?= strtolower(htmlspecialchars($ext)) ?>"><?= htmlspecialchars($ext) ?></span>
                    <?php endforeach; ?>
                </div>
            </section>

            <footer>Click any value to copy · Powered by AirAMP</footer>
        </div>

        <div class="toast" id="toast">Copied to clipboard</div>

        <script>
            let toastTimer;
            function showToast(msg) {
                const el = document.getElementById('toast');
                el.textContent = msg;
                el.classList.add('show');
                clearTimeout(toastTimer);
                toastTimer = setTimeout(() => el.classList.remove('show'), 2000);
            }
            function copyText(text) {
                navigator.clipboard.writeText(text.trim()).then(() => showToast('Copied to clipboard'));
            }
            function copyEnv() {
                const env = `DB_CONNECTION=mysql\nDB_HOST=127.0.0.1\nDB_PORT=<?= $mysqlPort ?>\nDB_USERNAME=root\nDB_PASSWORD=<?= htmlspecialchars($mysqlPassword, ENT_QUOTES) ?>`;
                copyText(env);
            }
            function filterExts(q) {
                const needle = q.trim().toLowerCase();
                document.querySelectorAll('#extList .tag').forEach(el => {
                    el.classList.toggle('hidden', needle !== '' && !el.dataset.ext.includes(needle));
                });
            }
        </script>
        </body>
        </html>
        """
    }

    private static func dbLauncherPHP(config: AppConfig) -> String {
        return """
        <?php
        if (file_exists(__DIR__ . '/phpmyadmin/index.php')) {
            header('Location: /phpMyAdmin/');
            exit;
        }
        ?>
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>AirAMP · Setup phpMyAdmin</title>
            <link rel="icon" href="\(faviconDataURI)">
            <style>
                :root { color-scheme: light dark; }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", system-ui, sans-serif;
                    margin: 0; min-height: 100vh; padding: 48px 24px;
                    display: flex; align-items: center; justify-content: center;
                    background:
                        radial-gradient(620px circle at 20% 10%, rgba(56, 189, 248, 0.16), transparent 60%),
                        radial-gradient(580px circle at 85% 20%, rgba(99, 102, 241, 0.15), transparent 60%),
                        #eef2f8;
                    color: #0f172a;
                }
                @media (prefers-color-scheme: dark) {
                    body { background: #0b0e16; color: #f1f5f9; }
                    .box { background: rgba(24, 29, 42, 0.72) !important; border-color: rgba(255,255,255,0.14) !important; }
                }
                .box {
                    max-width: 480px; width: 100%;
                    background: rgba(255,255,255,0.72);
                    backdrop-filter: blur(26px); -webkit-backdrop-filter: blur(26px);
                    border: 1px solid rgba(255,255,255,0.82);
                    border-radius: 26px; padding: 32px;
                    box-shadow: 0 20px 55px rgba(30, 58, 138, 0.08);
                    text-align: center;
                }
                .box svg { width: 48px; height: 48px; margin-bottom: 12px; }
                h2 { margin: 0 0 8px; font-size: 22px; }
                p { margin: 0 0 20px; color: #64748b; line-height: 1.5; font-size: 14.5px; }
                a.btn {
                    display: inline-block; padding: 10px 20px; border-radius: 999px;
                    text-decoration: none; font-weight: 550; font-size: 14px;
                    background: linear-gradient(135deg, #2563eb, #4f46e5); color: #fff;
                }
            </style>
        </head>
        <body>
            <div class="box">
                \(airampLogoSVG)
                <h2>phpMyAdmin isn’t installed yet</h2>
                <p>Open the <strong>Database</strong> tab in AirAMP and click <strong>Install phpMyAdmin</strong> to download and auto-configure phpMyAdmin in one click.</p>
                <a class="btn" href="/_airamp/">← Back to WebStart</a>
            </div>
        </body>
        </html>
        """
    }

    private static let phpMyAdminPdoDriverPHP = #"""
    <?php
    /**
     * AirAMP PDO-MySQL driver implementing phpMyAdmin's DbiExtension & ResultInterface.
     * Enables full phpMyAdmin functionality on PHP builds that include pdo_mysql without mysqli.
     */

    declare(strict_types=1);

    namespace PhpMyAdmin\Dbal;

    use Generator;
    use PDO;
    use PDOException;
    use PDOStatement;
    use PhpMyAdmin\FieldMetadata;
    use PhpMyAdmin\Query\Utilities;
    use stdClass;

    if (! defined('MYSQLI_TYPE_DECIMAL')) {
        define('MYSQLI_TYPE_DECIMAL', 0);
        define('MYSQLI_TYPE_TINY', 1);
        define('MYSQLI_TYPE_SHORT', 2);
        define('MYSQLI_TYPE_LONG', 3);
        define('MYSQLI_TYPE_FLOAT', 4);
        define('MYSQLI_TYPE_DOUBLE', 5);
        define('MYSQLI_TYPE_NULL', 6);
        define('MYSQLI_TYPE_TIMESTAMP', 7);
        define('MYSQLI_TYPE_LONGLONG', 8);
        define('MYSQLI_TYPE_INT24', 9);
        define('MYSQLI_TYPE_DATE', 10);
        define('MYSQLI_TYPE_TIME', 11);
        define('MYSQLI_TYPE_DATETIME', 12);
        define('MYSQLI_TYPE_YEAR', 13);
        define('MYSQLI_TYPE_NEWDATE', 14);
        define('MYSQLI_TYPE_BIT', 16);
        define('MYSQLI_TYPE_JSON', 245);
        define('MYSQLI_TYPE_NEWDECIMAL', 246);
        define('MYSQLI_TYPE_ENUM', 247);
        define('MYSQLI_TYPE_SET', 248);
        define('MYSQLI_TYPE_TINY_BLOB', 249);
        define('MYSQLI_TYPE_MEDIUM_BLOB', 250);
        define('MYSQLI_TYPE_LONG_BLOB', 251);
        define('MYSQLI_TYPE_BLOB', 252);
        define('MYSQLI_TYPE_VAR_STRING', 253);
        define('MYSQLI_TYPE_STRING', 254);
        define('MYSQLI_TYPE_GEOMETRY', 255);

        define('MYSQLI_NOT_NULL_FLAG', 1);
        define('MYSQLI_PRI_KEY_FLAG', 2);
        define('MYSQLI_UNIQUE_KEY_FLAG', 4);
        define('MYSQLI_MULTIPLE_KEY_FLAG', 8);
        define('MYSQLI_BLOB_FLAG', 16);
        define('MYSQLI_UNSIGNED_FLAG', 32);
        define('MYSQLI_ZEROFILL_FLAG', 64);
        define('MYSQLI_BINARY_FLAG', 128);
        define('MYSQLI_ENUM_FLAG', 256);
        define('MYSQLI_AUTO_INCREMENT_FLAG', 512);
        define('MYSQLI_TIMESTAMP_FLAG', 1024);
        define('MYSQLI_SET_FLAG', 2048);
        define('MYSQLI_NUM_FLAG', 32768);
        define('MYSQLI_ASSOC', 1);
        define('MYSQLI_NUM', 2);
        define('MYSQLI_BOTH', 3);
    }

    final class PdoLink
    {
        public PDO $pdo;
        public string $hostInfo;
        public int $errno = 0;
        public string $error = '';
        public int $affectedRows = 0;
        public int $warning_count = 0;
        public ?PDOStatement $multiStmt = null;
        public bool $multiHasPendingFirst = false;

        public function __construct(PDO $pdo, string $hostInfo)
        {
            $this->pdo = $pdo;
            $this->hostInfo = $hostInfo;
        }
    }

    final class PdoResult implements ResultInterface
    {
        /** @var array<int, array<int, string|null>> */
        private array $numericRows = [];

        /** @var array<int, array<string, string|null>> */
        private array $assocRows = [];

        /** @var array<int, FieldMetadata> */
        private array $fieldsMeta = [];

        /** @var array<int, string> */
        private array $fieldNames = [];

        private int $cursor = 0;
        private int $numFields = 0;

        public function __construct(?PDOStatement $stmt = null)
        {
            if ($stmt === null) {
                return;
            }

            $colCount = $stmt->columnCount();
            $this->numFields = $colCount;
            if ($colCount <= 0) {
                return;
            }

            for ($i = 0; $i < $colCount; $i++) {
                $meta = $stmt->getColumnMeta($i) ?: [];
                $name = (string) ($meta['name'] ?? ('col_' . $i));
                $this->fieldNames[] = $name;
                $this->fieldsMeta[] = self::buildFieldMetadata($meta, $name);
            }

            $rawRows = $stmt->fetchAll(PDO::FETCH_NUM);
            foreach ($rawRows as $numRow) {
                $strNum = [];
                $assoc = [];
                foreach ($numRow as $idx => $val) {
                    $strVal = $val === null ? null : (string) $val;
                    $strNum[$idx] = $strVal;
                    $assoc[$this->fieldNames[$idx] ?? (string) $idx] = $strVal;
                }
                $this->numericRows[] = $strNum;
                $this->assocRows[] = $assoc;
            }
        }

        public function getIterator(): Generator
        {
            foreach ($this->assocRows as $row) {
                yield $row;
            }
        }

        public function fetchAssoc(): array
        {
            if ($this->cursor >= count($this->assocRows)) {
                return [];
            }

            return $this->assocRows[$this->cursor++];
        }

        public function fetchRow(): array
        {
            if ($this->cursor >= count($this->numericRows)) {
                return [];
            }

            return $this->numericRows[$this->cursor++];
        }

        public function fetchValue($field = 0)
        {
            if (is_string($field)) {
                $row = $this->fetchAssoc();
            } else {
                $row = $this->fetchRow();
            }

            return $row[$field] ?? false;
        }

        public function fetchAllAssoc(): array
        {
            return $this->assocRows;
        }

        public function fetchAllColumn(): array
        {
            $col = [];
            foreach ($this->numericRows as $row) {
                $col[] = $row[0] ?? null;
            }

            return $col;
        }

        public function fetchAllKeyPair(): array
        {
            $pairs = [];
            foreach ($this->numericRows as $row) {
                $pairs[(string) ($row[0] ?? '')] = $row[1] ?? null;
            }

            return $pairs;
        }

        public function numFields(): int
        {
            return $this->numFields;
        }

        public function numRows()
        {
            return count($this->numericRows);
        }

        public function seek(int $offset): bool
        {
            if ($offset < 0 || $offset > count($this->numericRows)) {
                return false;
            }
            $this->cursor = $offset;

            return true;
        }

        public function getFieldsMeta(): array
        {
            return $this->fieldsMeta;
        }

        public function getFieldNames(): array
        {
            return $this->fieldNames;
        }

        /** @param array<string, mixed> $meta */
        private static function buildFieldMetadata(array $meta, string $name): FieldMetadata
        {
            $native = strtoupper((string) ($meta['native_type'] ?? 'VAR_STRING'));
            $typeMap = [
                'TINY' => MYSQLI_TYPE_TINY,
                'SHORT' => MYSQLI_TYPE_SHORT,
                'LONG' => MYSQLI_TYPE_LONG,
                'INT24' => MYSQLI_TYPE_INT24,
                'LONGLONG' => MYSQLI_TYPE_LONGLONG,
                'FLOAT' => MYSQLI_TYPE_FLOAT,
                'DOUBLE' => MYSQLI_TYPE_DOUBLE,
                'DECIMAL' => MYSQLI_TYPE_DECIMAL,
                'NEWDECIMAL' => MYSQLI_TYPE_NEWDECIMAL,
                'DATE' => MYSQLI_TYPE_DATE,
                'NEWDATE' => MYSQLI_TYPE_NEWDATE,
                'TIME' => MYSQLI_TYPE_TIME,
                'DATETIME' => MYSQLI_TYPE_DATETIME,
                'TIMESTAMP' => MYSQLI_TYPE_TIMESTAMP,
                'YEAR' => MYSQLI_TYPE_YEAR,
                'BIT' => MYSQLI_TYPE_BIT,
                'JSON' => MYSQLI_TYPE_JSON,
                'ENUM' => MYSQLI_TYPE_ENUM,
                'SET' => MYSQLI_TYPE_SET,
                'TINY_BLOB' => MYSQLI_TYPE_TINY_BLOB,
                'MEDIUM_BLOB' => MYSQLI_TYPE_MEDIUM_BLOB,
                'LONG_BLOB' => MYSQLI_TYPE_LONG_BLOB,
                'BLOB' => MYSQLI_TYPE_BLOB,
                'STRING' => MYSQLI_TYPE_STRING,
                'VAR_STRING' => MYSQLI_TYPE_VAR_STRING,
                'GEOMETRY' => MYSQLI_TYPE_GEOMETRY,
                'NULL' => MYSQLI_TYPE_NULL,
            ];
            $fieldType = $typeMap[$native] ?? MYSQLI_TYPE_VAR_STRING;

            $flags = 0;
            $pdoFlags = is_array($meta['flags'] ?? null) ? $meta['flags'] : [];
            foreach ($pdoFlags as $flag) {
                switch (strtolower((string) $flag)) {
                    case 'not_null':
                        $flags |= MYSQLI_NOT_NULL_FLAG;
                        break;
                    case 'primary_key':
                        $flags |= MYSQLI_PRI_KEY_FLAG;
                        break;
                    case 'unique_key':
                        $flags |= MYSQLI_UNIQUE_KEY_FLAG;
                        break;
                    case 'multiple_key':
                        $flags |= MYSQLI_MULTIPLE_KEY_FLAG;
                        break;
                    case 'blob':
                        $flags |= MYSQLI_BLOB_FLAG;
                        break;
                    case 'unsigned':
                        $flags |= MYSQLI_UNSIGNED_FLAG;
                        break;
                    case 'zerofill':
                        $flags |= MYSQLI_ZEROFILL_FLAG;
                        break;
                }
            }

            $obj = new stdClass();
            $obj->name = $name;
            $obj->orgname = $name;
            $obj->table = (string) ($meta['table'] ?? '');
            $obj->orgtable = (string) ($meta['table'] ?? '');
            $obj->charsetnr = 45; // utf8mb4
            $obj->decimals = (int) ($meta['precision'] ?? 0);
            $obj->length = (int) ($meta['len'] ?? 0);

            return new FieldMetadata($fieldType, $flags, $obj);
        }
    }

    final class PdoStmt
    {
        private PDOStatement $stmt;
        /** @var array<int, mixed> */
        private array $boundParams = [];

        public function __construct(PDOStatement $stmt)
        {
            $this->stmt = $stmt;
        }

        public function bind_param(string $types, &...$vars): bool
        {
            $this->boundParams = [];
            foreach ($vars as $idx => $val) {
                $this->boundParams[$idx + 1] = $val;
            }

            return true;
        }

        public function execute(): bool
        {
            try {
                if (empty($this->boundParams)) {
                    return $this->stmt->execute();
                }

                return $this->stmt->execute(array_values($this->boundParams));
            } catch (PDOException $e) {
                return false;
            }
        }

        public function get_result(): PdoResult
        {
            return new PdoResult($this->stmt);
        }

        public function close(): bool
        {
            return $this->stmt->closeCursor();
        }
    }

    class DbiPdoMysql implements DbiExtension
    {
        private int $lastConnectErrno = 0;
        private string $lastConnectError = '';

        public function connect($user, $password, array $server)
        {
            $host = empty($server['host']) ? '127.0.0.1' : (string) $server['host'];
            $port = ! empty($server['port']) ? (int) $server['port'] : 3306;
            $socket = ! empty($server['socket']) ? (string) $server['socket'] : '';

            if ($socket !== '' && ($host === 'localhost' || $host === '127.0.0.1') && empty($server['port'])) {
                $dsn = 'mysql:unix_socket=' . $socket . ';charset=utf8mb4';
                $hostInfo = 'Localhost via UNIX socket';
            } else {
                $dsnHost = $host === 'localhost' ? '127.0.0.1' : $host;
                $dsn = sprintf('mysql:host=%s;port=%d;charset=utf8mb4', $dsnHost, $port);
                $hostInfo = $dsnHost . ' via TCP/IP';
            }

            $bufferedAttr = defined('Pdo\\Mysql::ATTR_USE_BUFFERED_QUERY')
                ? constant('Pdo\\Mysql::ATTR_USE_BUFFERED_QUERY')
                : PDO::MYSQL_ATTR_USE_BUFFERED_QUERY;
            $options = [
                PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
                PDO::ATTR_STRINGIFY_FETCHES => true,
                PDO::ATTR_EMULATE_PREPARES => true,
                $bufferedAttr => true,
            ];
            if (! empty($GLOBALS['cfg']['PersistentConnections'])) {
                $options[PDO::ATTR_PERSISTENT] = true;
            }

            try {
                $pdo = new PDO($dsn, (string) $user, (string) $password, $options);
                $this->lastConnectErrno = 0;
                $this->lastConnectError = '';

                return new PdoLink($pdo, $hostInfo);
            } catch (PDOException $e) {
                $this->lastConnectErrno = (int) ($e->errorInfo[1] ?? $e->getCode() ?: 2002);
                $this->lastConnectError = (string) ($e->errorInfo[2] ?? $e->getMessage());

                return false;
            }
        }

        public function selectDb($databaseName, $link): bool
        {
            if (! ($link instanceof PdoLink)) {
                return false;
            }

            try {
                $escaped = str_replace('`', '``', (string) $databaseName);
                $link->pdo->exec('USE `' . $escaped . '`');
                $link->errno = 0;
                $link->error = '';

                return true;
            } catch (PDOException $e) {
                $this->recordError($link, $e);

                return false;
            }
        }

        public function realQuery(string $query, $link, int $options)
        {
            if (! ($link instanceof PdoLink)) {
                return false;
            }

            try {
                $stmt = $link->pdo->query($query);
                if ($stmt === false) {
                    return false;
                }
                $link->errno = 0;
                $link->error = '';
                $link->affectedRows = $stmt->rowCount();
                $result = new PdoResult($stmt);
                $stmt->closeCursor();

                return $result;
            } catch (PDOException $e) {
                $this->recordError($link, $e);

                return false;
            }
        }

        public function realMultiQuery($link, $query): bool
        {
            if (! ($link instanceof PdoLink)) {
                return false;
            }

            try {
                $stmt = $link->pdo->query((string) $query);
                if ($stmt === false) {
                    return false;
                }
                $link->errno = 0;
                $link->error = '';
                $link->affectedRows = $stmt->rowCount();
                $link->multiStmt = $stmt;
                $link->multiHasPendingFirst = true;

                return true;
            } catch (PDOException $e) {
                $this->recordError($link, $e);
                $link->multiStmt = null;
                $link->multiHasPendingFirst = false;

                return false;
            }
        }

        public function moreResults($link): bool
        {
            if (! ($link instanceof PdoLink) || $link->multiStmt === null) {
                return false;
            }

            return $link->multiHasPendingFirst;
        }

        public function nextResult($link): bool
        {
            if (! ($link instanceof PdoLink) || $link->multiStmt === null) {
                return false;
            }

            try {
                $hasNext = $link->multiStmt->nextRowset();
                $link->multiHasPendingFirst = $hasNext;
                if (! $hasNext) {
                    $link->multiStmt->closeCursor();
                    $link->multiStmt = null;
                } else {
                    $link->affectedRows = $link->multiStmt->rowCount();
                }

                return $hasNext;
            } catch (PDOException $e) {
                $this->recordError($link, $e);
                $link->multiStmt = null;
                $link->multiHasPendingFirst = false;

                return false;
            }
        }

        public function storeResult($link)
        {
            if (! ($link instanceof PdoLink) || $link->multiStmt === null) {
                return false;
            }

            if ($link->multiStmt->columnCount() <= 0) {
                return false;
            }

            return new PdoResult($link->multiStmt);
        }

        public function getHostInfo($link)
        {
            return $link instanceof PdoLink ? $link->hostInfo : '127.0.0.1 via TCP/IP';
        }

        public function getProtoInfo($link)
        {
            return 10;
        }

        public function getClientInfo()
        {
            return 'mysqlnd (PDO)';
        }

        public function getError($link): string
        {
            $GLOBALS['errno'] = 0;

            if ($link instanceof PdoLink) {
                $errorNumber = $link->errno;
                $errorMessage = $link->error;
            } else {
                $errorNumber = $this->lastConnectErrno;
                $errorMessage = $this->lastConnectError;
            }

            if ($errorNumber === 0 || $errorMessage === '') {
                return '';
            }

            $GLOBALS['errno'] = $errorNumber;

            return Utilities::formatError($errorNumber, $errorMessage);
        }

        public function affectedRows($link)
        {
            return $link instanceof PdoLink ? $link->affectedRows : 0;
        }

        public function escapeString($link, $string)
        {
            $str = (string) $string;
            if ($link instanceof PdoLink) {
                $quoted = $link->pdo->quote($str);
                if (is_string($quoted) && strlen($quoted) >= 2 && $quoted[0] === "'" && $quoted[strlen($quoted) - 1] === "'") {
                    return substr($quoted, 1, -1);
                }
            }

            return str_replace(
                ["\\", "\0", "\n", "\r", "'", '"', "\x1a"],
                ["\\\\", "\\0", "\\n", "\\r", "\\'", '\\"', "\\Z"],
                $str
            );
        }

        public function prepare($link, string $query)
        {
            if (! ($link instanceof PdoLink)) {
                return false;
            }

            try {
                $stmt = $link->pdo->prepare($query);

                return $stmt === false ? false : new PdoStmt($stmt);
            } catch (PDOException $e) {
                $this->recordError($link, $e);

                return false;
            }
        }

        private function recordError(PdoLink $link, PDOException $e): void
        {
            $link->errno = (int) ($e->errorInfo[1] ?? $e->getCode() ?: 1064);
            $link->error = (string) ($e->errorInfo[2] ?? $e->getMessage());
        }
    }
    """#
}
