import Foundation

enum PHPManagerError: LocalizedError {
    case catalogUnavailable(String)
    case downloadFailed(String)
    case extractionFailed(String)
    case binaryNotFound(String)

    var errorDescription: String? {
        switch self {
        case .catalogUnavailable(let msg): return "Could not fetch PHP catalog: \(msg)"
        case .downloadFailed(let msg): return "Download failed: \(msg)"
        case .extractionFailed(let msg): return "Extraction failed: \(msg)"
        case .binaryNotFound(let msg): return "PHP binary not found: \(msg)"
        }
    }
}

final class PHPManager: Sendable {
    let layout: DirectoryLayout

    init(layout: DirectoryLayout) {
        self.layout = layout
    }

    // MARK: - Discovery

    func discoverInstalled(customRecords: [CustomPHPRecord]) async -> [InstalledPHPVersion] {
        var found: [InstalledPHPVersion] = []
        var seenCanonicalPaths = Set<String>()
        let fm = FileManager.default

        func registerCandidate(
            id: String,
            cliPath: String,
            fpmPath: String?,
            source: PHPSource,
            installDir: String,
            customLabel: String? = nil
        ) async {
            let validCLI = fm.isExecutableFile(atPath: cliPath) ? cliPath : ""
            let validFPM = fpmPath.flatMap { fm.isExecutableFile(atPath: $0) ? $0 : nil }
            guard !validCLI.isEmpty || validFPM != nil else { return }

            let keyPath = URL(fileURLWithPath: !validCLI.isEmpty ? validCLI : (validFPM ?? "")).resolvingSymlinksInPath().path
            if seenCanonicalPaths.contains(keyPath) { return }

            let detectedVersion = await probePHPVersion(cliPath: validCLI, fpmPath: validFPM) ?? "unknown"
            seenCanonicalPaths.insert(keyPath)

            found.append(InstalledPHPVersion(
                id: id,
                version: detectedVersion,
                minorVersion: InstalledPHPVersion.minorString(from: detectedVersion),
                cliPath: validCLI,
                fpmPath: validFPM,
                source: source,
                installDirectory: installDir,
                customLabel: customLabel
            ))
        }

        // 1. Managed AirAMP PHP versions
        if let entries = try? fm.contentsOfDirectory(at: layout.managedPHPDir, includingPropertiesForKeys: [.isDirectoryKey]) {
            for dir in entries where dir.hasDirectoryPath {
                let name = dir.lastPathComponent
                let cli = dir.appendingPathComponent("bin/php").path
                let fpm = dir.appendingPathComponent("bin/php-fpm").path
                await registerCandidate(
                    id: "managed-\(name)",
                    cliPath: cli,
                    fpmPath: fpm,
                    source: .managed,
                    installDir: dir.path
                )
            }
        }

        // 2. Custom user-added PHP versions
        for custom in customRecords {
            let dir = URL(fileURLWithPath: !custom.cliPath.isEmpty ? custom.cliPath : (custom.fpmPath ?? ""))
                .deletingLastPathComponent().path
            await registerCandidate(
                id: custom.id,
                cliPath: custom.cliPath,
                fpmPath: custom.fpmPath,
                source: .custom,
                installDir: dir,
                customLabel: custom.label
            )
        }

        // 3. Homebrew (Apple Silicon & Intel)
        for brewRoot in ["/opt/homebrew", "/usr/local"] {
            let optDir = URL(fileURLWithPath: "\(brewRoot)/opt")
            if let items = try? fm.contentsOfDirectory(at: optDir, includingPropertiesForKeys: nil) {
                for item in items where item.lastPathComponent == "php" || item.lastPathComponent.hasPrefix("php@") {
                    let cli = item.appendingPathComponent("bin/php").path
                    let fpm = item.appendingPathComponent("sbin/php-fpm").path
                    await registerCandidate(
                        id: "homebrew-\(item.lastPathComponent)",
                        cliPath: cli,
                        fpmPath: fpm,
                        source: .homebrew,
                        installDir: item.path
                    )
                }
            }
        }

        // 4. Existing MAMP installs (if user is migrating from MAMP!)
        let mampPHPDir = URL(fileURLWithPath: "/Applications/MAMP/bin/php")
        if let items = try? fm.contentsOfDirectory(at: mampPHPDir, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix("php") {
                let cli = item.appendingPathComponent("bin/php").path
                let fpm = item.appendingPathComponent("sbin/php-fpm").path
                await registerCandidate(
                    id: "mamp-\(item.lastPathComponent)",
                    cliPath: cli,
                    fpmPath: fpm,
                    source: .mamp,
                    installDir: item.path
                )
            }
        }

        // 5. Fallback system/PATH php
        for candidate in ["/opt/homebrew/bin/php", "/usr/local/bin/php", "/usr/bin/php"] {
            if fm.isExecutableFile(atPath: candidate) {
                let fpmGuess = candidate
                    .replacingOccurrences(of: "/bin/php", with: "/sbin/php-fpm")
                await registerCandidate(
                    id: "system-\(DirectoryLayout.shortHash(candidate))",
                    cliPath: candidate,
                    fpmPath: fm.isExecutableFile(atPath: fpmGuess) ? fpmGuess : nil,
                    source: .system,
                    installDir: URL(fileURLWithPath: candidate).deletingLastPathComponent().path
                )
            }
        }

        return found.sorted { lhs, rhs in
            if lhs.semverTuple != rhs.semverTuple {
                return lhs.semverTuple > rhs.semverTuple
            }
            if lhs.source == .managed && rhs.source != .managed { return true }
            if rhs.source == .managed && lhs.source != .managed { return false }
            return lhs.id < rhs.id
        }
    }

    func probePHPVersion(cliPath: String, fpmPath: String?) async -> String? {
        if !cliPath.isEmpty && FileManager.default.isExecutableFile(atPath: cliPath) {
            if let res = try? await ProcessRunner.run(executable: cliPath, arguments: ["-r", "echo PHP_VERSION;"]),
               res.succeeded {
                let v = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !v.isEmpty { return v }
            }
            if let res = try? await ProcessRunner.run(executable: cliPath, arguments: ["-v"]),
               let parsed = Self.extractVersionFromBanner(res.stdout) {
                return parsed
            }
        }
        if let fpmPath, FileManager.default.isExecutableFile(atPath: fpmPath) {
            if let res = try? await ProcessRunner.run(executable: fpmPath, arguments: ["-v"]),
               let parsed = Self.extractVersionFromBanner(res.stdout) {
                return parsed
            }
        }
        return nil
    }

    static func extractVersionFromBanner(_ output: String) -> String? {
        // Matches "PHP 8.4.8 (cli)" or "PHP 8.3.17 (fpm-fcgi)"
        let pattern = #"PHP\s+(\d+\.\d+\.\d+[A-Za-z0-9.-]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(match.range(at: 1), in: output) else {
            return nil
        }
        return String(output[range])
    }

    // MARK: - Remote Catalog (static-php-cli / dl.static-php.dev)

    func fetchRemoteCatalog() async throws -> [RemotePHPVersion] {
        let arch = ProcessRunner.machineArchitecture
        let endpoints: [(url: String, channel: String)] = [
            ("https://dl.static-php.dev/static-php-cli/bulk/", "bulk"),
            ("https://dl.static-php.dev/static-php-cli/common/", "common"),
            ("https://dl.static-php.dev/v3/php-bin/bulk/", "bulk"),
            ("https://dl.static-php.dev/v3/php-bin/common/", "common")
        ]

        var merged: [String: RemotePHPVersion] = [:]
        var lastError: String = "No endpoints responded"

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.timeoutIntervalForRequest = 15
        sessionConfig.timeoutIntervalForResource = 25
        let session = URLSession(configuration: sessionConfig)

        for endpoint in endpoints {
            guard let url = URL(string: endpoint.url) else { continue }
            do {
                var request = URLRequest(url: url)
                request.setValue("AirAMP/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let html = String(data: data, encoding: .utf8) else {
                    continue
                }

                let parsed = Self.parseStaticPHPIndexHTML(
                    html,
                    baseURL: url,
                    channel: endpoint.channel,
                    arch: arch
                )
                for item in parsed {
                    // Prefer "bulk" over "common" if same exact version exists, and prefer entries with FPM
                    if let existing = merged[item.version] {
                        let mergedCLI = existing.cliURL ?? item.cliURL
                        let mergedFPM = existing.fpmURL ?? item.fpmURL
                        let preferredChannel = (existing.channel == "bulk" || item.channel == "bulk") ? "bulk" : existing.channel
                        merged[item.version] = RemotePHPVersion(
                            id: "\(item.version)-\(preferredChannel)",
                            version: item.version,
                            minorVersion: item.minorVersion,
                            channel: preferredChannel,
                            cliURL: existing.channel == "bulk" ? (existing.cliURL ?? item.cliURL) : (item.cliURL ?? mergedCLI),
                            fpmURL: existing.channel == "bulk" ? (existing.fpmURL ?? item.fpmURL) : (item.fpmURL ?? mergedFPM)
                        )
                    } else {
                        merged[item.version] = item
                    }
                }
            } catch {
                lastError = error.localizedDescription
            }
        }

        // Fallback: query staticphp.sh JSON API per PHP minor branch if directory indexes were empty
        if merged.isEmpty {
            let branches = ["8.5", "8.4", "8.3", "8.2", "8.1", "8.0", "7.4"]
            for branch in branches {
                if let resolved = await fetchFromStaticPHPAPI(branch: branch, arch: arch, session: session) {
                    merged[resolved.version] = resolved
                }
            }
        }

        if merged.isEmpty {
            throw PHPManagerError.catalogUnavailable(lastError)
        }

        // Keep newest patch version per minor branch AND allow showing all versions sorted descending
        return merged.values.sorted { lhs, rhs in
            lhs.semverTuple > rhs.semverTuple
        }
    }

    /// Finds the newest patch release in the same minor branch (e.g. 8.5.14 -> 8.5.15)
    /// for a AirAMP-managed PHP installation, without jumping across minor branches.
    static func latestPatchUpdate(
        for installed: InstalledPHPVersion,
        in catalog: [RemotePHPVersion]
    ) -> RemotePHPVersion? {
        guard installed.source == .managed else { return nil }
        let candidates = catalog.filter {
            $0.minorVersion == installed.minorVersion && $0.semverTuple > installed.semverTuple
        }
        return candidates.max { $0.semverTuple < $1.semverTuple }
    }

    func copyIniIfPresent(fromVersionID oldID: String, toVersionID newID: String) {
        let fm = FileManager.default
        let oldIni = layout.phpIniFile(forVersionID: oldID)
        let newIni = layout.phpIniFile(forVersionID: newID)
        guard fm.fileExists(atPath: oldIni.path) else { return }
        if fm.fileExists(atPath: newIni.path) {
            try? fm.removeItem(at: newIni)
        }
        try? fm.copyItem(at: oldIni, to: newIni)
    }

    func isTerminalSymlinkPointing(to cliPath: String) -> Bool {
        let linkURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin/php")
        guard let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: linkURL.path) else {
            return false
        }
        return dest == cliPath
    }

    private func fetchFromStaticPHPAPI(
        branch: String,
        arch: String,
        session: URLSession
    ) async -> RemotePHPVersion? {
        var resolvedVersion: String?
        var cliURL: URL?
        var fpmURL: URL?
        var chosenChannel = "bulk"

        for sapi in ["fpm", "cli"] {
            for combo in ["bulk", "common"] {
                let urlStr = "https://staticphp.sh/fetch.php?combination=\(combo)&version=\(branch)&os=macos&arch=\(arch)&sapi=\(sapi)&format=json"
                guard let reqURL = URL(string: urlStr) else { continue }
                var req = URLRequest(url: reqURL)
                req.setValue("AirAMP/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
                guard let (data, resp) = try? await session.data(for: req),
                      let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                let rawURL = (obj["url"] as? String) ?? (obj["download_url"] as? String)
                guard let rawURL, let parsedURL = URL(string: rawURL) else { continue }
                if let ver = (obj["version"] as? String) ?? Self.extractSemverFromFilename(parsedURL.lastPathComponent) {
                    resolvedVersion = ver
                }
                if sapi == "fpm" { fpmURL = parsedURL }
                if sapi == "cli" { cliURL = parsedURL }
                chosenChannel = combo
                break
            }
        }

        guard cliURL != nil || fpmURL != nil else { return nil }
        let version = resolvedVersion ?? "\(branch).0"
        return RemotePHPVersion(
            id: "\(version)-\(chosenChannel)",
            version: version,
            minorVersion: InstalledPHPVersion.minorString(from: version),
            channel: chosenChannel,
            cliURL: cliURL,
            fpmURL: fpmURL
        )
    }

    private static func extractSemverFromFilename(_ name: String) -> String? {
        let pattern = #"php-(\d+\.\d+\.\d+)-"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let range = Range(match.range(at: 1), in: name) else {
            return nil
        }
        return String(name[range])
    }

    static func parseStaticPHPIndexHTML(
        _ html: String,
        baseURL: URL,
        channel: String,
        arch: String
    ) -> [RemotePHPVersion] {
        // Matches href="php-8.4.8-fpm-macos-aarch64.tar.gz" or full URLs
        let escapedArch = NSRegularExpression.escapedPattern(for: arch)
        let pattern = #"href=["']([^"']*php-(\d+\.\d+\.\d+)-(cli|fpm)-macos-\#(escapedArch)\.tar\.gz)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        var cliByVersion: [String: URL] = [:]
        var fpmByVersion: [String: URL] = [:]

        let nsRange = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: nsRange) {
            guard let hrefRange = Range(match.range(at: 1), in: html),
                  let verRange = Range(match.range(at: 2), in: html),
                  let sapiRange = Range(match.range(at: 3), in: html) else {
                continue
            }
            let href = String(html[hrefRange])
            let version = String(html[verRange])
            let sapi = String(html[sapiRange]).lowercased()

            guard let resolvedURL = URL(string: href, relativeTo: baseURL)?.absoluteURL else { continue }
            if sapi == "cli" {
                cliByVersion[version] = resolvedURL
            } else if sapi == "fpm" {
                fpmByVersion[version] = resolvedURL
            }
        }

        let allVersions = Set(cliByVersion.keys).union(fpmByVersion.keys)
        return allVersions.map { version in
            RemotePHPVersion(
                id: "\(version)-\(channel)",
                version: version,
                minorVersion: InstalledPHPVersion.minorString(from: version),
                channel: channel,
                cliURL: cliByVersion[version],
                fpmURL: fpmByVersion[version]
            )
        }.sorted { $0.semverTuple > $1.semverTuple }
    }

    // MARK: - Download & Install

    func installRemoteVersion(
        _ remote: RemotePHPVersion,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> InstalledPHPVersion {
        try layout.ensureDirectories()
        let fm = FileManager.default
        let targetDir = layout.managedPHPDir.appendingPathComponent(remote.version, isDirectory: true)
        let binDir = targetDir.appendingPathComponent("bin", isDirectory: true)
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("airamp-php-\(remote.version)-\(UUID().uuidString)", isDirectory: true)

        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        var tasks: [(label: String, url: URL, expectedName: String)] = []
        if let fpmURL = remote.fpmURL {
            tasks.append(("PHP-FPM \(remote.version)", fpmURL, "php-fpm"))
        }
        if let cliURL = remote.cliURL {
            tasks.append(("PHP CLI \(remote.version)", cliURL, "php"))
        }
        guard !tasks.isEmpty else {
            throw PHPManagerError.downloadFailed("No macOS binaries available for PHP \(remote.version)")
        }

        try fm.createDirectory(at: binDir, withIntermediateDirectories: true)

        for (index, item) in tasks.enumerated() {
            let baseProgress = Double(index) / Double(tasks.count)
            let span = 1.0 / Double(tasks.count)
            onProgress(baseProgress, "Downloading \(item.label)…")

            let archiveURL = tmpDir.appendingPathComponent("\(item.expectedName).tar.gz")
            try await downloadFile(from: item.url, to: archiveURL) { fraction in
                onProgress(baseProgress + fraction * span * 0.85, "Downloading \(item.label) (\(Int(fraction * 100))%)…")
            }

            onProgress(baseProgress + span * 0.9, "Extracting \(item.label)…")
            let extractDir = tmpDir.appendingPathComponent("extract-\(item.expectedName)", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let tarResult = try await ProcessRunner.run(
                executable: "/usr/bin/tar",
                arguments: ["-xzf", archiveURL.path, "-C", extractDir.path]
            )
            guard tarResult.succeeded else {
                throw PHPManagerError.extractionFailed(tarResult.stderr.isEmpty ? "tar exited with code \(tarResult.exitCode)" : tarResult.stderr)
            }

            guard let binaryURL = findBinary(named: item.expectedName, inside: extractDir) else {
                throw PHPManagerError.binaryNotFound("Could not locate '\(item.expectedName)' inside archive.")
            }

            let destination = binDir.appendingPathComponent(item.expectedName)
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: binaryURL, to: destination)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)

            // Clear quarantine xattr if macOS added one
            _ = try? await ProcessRunner.run(
                executable: "/usr/bin/xattr",
                arguments: ["-d", "com.apple.quarantine", destination.path]
            )
        }

        let cliPath = binDir.appendingPathComponent("php").path
        let fpmPath = binDir.appendingPathComponent("php-fpm").path
        let validCLI = fm.isExecutableFile(atPath: cliPath) ? cliPath : ""
        let validFPM = fm.isExecutableFile(atPath: fpmPath) ? fpmPath : nil

        let version = await probePHPVersion(cliPath: validCLI, fpmPath: validFPM) ?? remote.version
        let id = "managed-\(remote.version)"
        let installed = InstalledPHPVersion(
            id: id,
            version: version,
            minorVersion: InstalledPHPVersion.minorString(from: version),
            cliPath: validCLI,
            fpmPath: validFPM,
            source: .managed,
            installDirectory: targetDir.path,
            customLabel: nil
        )

        // Ensure default php.ini exists
        _ = try ensureIniFile(for: installed)
        onProgress(1.0, "PHP \(version) installed!")
        layout.appendAppLog("Installed managed PHP \(version) (CLI: \(!validCLI.isEmpty), FPM: \(validFPM != nil))")
        return installed
    }

    func uninstallManagedVersion(_ version: InstalledPHPVersion) throws {
        guard version.source == .managed else { return }
        let dir = URL(fileURLWithPath: version.installDirectory)
        guard dir.path.hasPrefix(layout.managedPHPDir.path) else { return }
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
        let iniFile = layout.phpIniFile(forVersionID: version.id)
        if FileManager.default.fileExists(atPath: iniFile.path) {
            try? FileManager.default.removeItem(at: iniFile)
        }
        layout.appendAppLog("Uninstalled managed PHP \(version.version)")
    }

    private func findBinary(named name: String, inside directory: URL) -> URL? {
        let fm = FileManager.default
        let direct = directory.appendingPathComponent(name)
        if fm.fileExists(atPath: direct.path) {
            return direct
        }
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return nil
        }
        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent == name {
                return fileURL
            }
        }
        return nil
    }

    private func downloadFile(
        from remoteURL: URL,
        to localURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let delegate = DownloadProgressDelegate(onProgress: onProgress)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: remoteURL)
        request.setValue("AirAMP/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let (tempURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw PHPManagerError.downloadFailed("HTTP \(code) while fetching \(remoteURL.lastPathComponent)")
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: localURL.path) {
            try fm.removeItem(at: localURL)
        }
        try fm.moveItem(at: tempURL, to: localURL)
    }

    // MARK: - php.ini Management

    func ensureIniFile(for version: InstalledPHPVersion) throws -> URL {
        try layout.ensureDirectories()
        let iniURL = layout.phpIniFile(forVersionID: version.id)
        if !FileManager.default.fileExists(atPath: iniURL.path) {
            let content = Self.defaultIniTemplate(
                settings: PHPIniSettings(),
                errorLogPath: layout.phpErrorLogFile.path,
                mysqlSocketPath: layout.mysqlSocketFile.path
            )
            try content.write(to: iniURL, atomically: true, encoding: .utf8)
        }
        return iniURL
    }

    func readRawIni(for version: InstalledPHPVersion) throws -> String {
        let url = try ensureIniFile(for: version)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func writeRawIni(_ content: String, for version: InstalledPHPVersion) throws {
        let url = try ensureIniFile(for: version)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    func readIniSettings(for version: InstalledPHPVersion) throws -> PHPIniSettings {
        let raw = try readRawIni(for: version)
        return PHPIniParser.parse(raw)
    }

    func writeIniSettings(_ settings: PHPIniSettings, for version: InstalledPHPVersion) throws {
        let raw = try readRawIni(for: version)
        let updated = PHPIniParser.apply(settings, to: raw)
        try writeRawIni(updated, for: version)
    }

    // MARK: - Terminal CLI Symlink

    func linkCLIToUserLocalBin(_ version: InstalledPHPVersion) throws -> String {
        guard version.hasCLI else {
            throw PHPManagerError.binaryNotFound("PHP \(version.version) has no CLI binary.")
        }
        let localBin = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)
        let linkURL = localBin.appendingPathComponent("php")
        if FileManager.default.fileExists(atPath: linkURL.path) || (try? FileManager.default.attributesOfItem(atPath: linkURL.path)) != nil {
            try FileManager.default.removeItem(at: linkURL)
        }
        try FileManager.default.createSymbolicLink(atPath: linkURL.path, withDestinationPath: version.cliPath)
        layout.appendAppLog("Linked ~/.local/bin/php -> \(version.cliPath)")
        return linkURL.path
    }

    static func defaultIniTemplate(
        settings: PHPIniSettings,
        errorLogPath: String,
        mysqlSocketPath: String
    ) -> String {
        """
        ; AirAMP Managed php.ini
        ; Changes take effect automatically when you click Save & Reload.

        [PHP]
        engine = On
        short_open_tag = Off
        memory_limit = \(settings.memoryLimit)
        upload_max_filesize = \(settings.uploadMaxFilesize)
        post_max_size = \(settings.postMaxSize)
        max_execution_time = \(settings.maxExecutionTime)
        max_input_time = 120
        max_input_vars = 5000

        error_reporting = \(settings.errorReporting)
        display_errors = \(settings.displayErrors ? "On" : "Off")
        display_startup_errors = \(settings.displayStartupErrors ? "On" : "Off")
        log_errors = On
        error_log = "\(errorLogPath)"

        [Date]
        date.timezone = "\(settings.timezone)"

        [MySQLi]
        mysqli.default_socket = "\(mysqlSocketPath)"

        [Pdo_mysql]
        pdo_mysql.default_socket = "\(mysqlSocketPath)"

        [opcache]
        opcache.enable = \(settings.opcacheEnable ? "1" : "0")
        opcache.memory_consumption = 128
        opcache.max_accelerated_files = 10000
        opcache.revalidate_freq = 0
        """
    }
}

enum PHPIniParser {
    static func parse(_ content: String) -> PHPIniSettings {
        var settings = PHPIniSettings()
        for rawLine in content.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix(";") || trimmed.hasPrefix("#") || trimmed.hasPrefix("[") {
                continue
            }
            guard let eqIndex = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eqIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let val = trimmed[trimmed.index(after: eqIndex)...]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))

            switch key {
            case "memory_limit": settings.memoryLimit = val
            case "upload_max_filesize": settings.uploadMaxFilesize = val
            case "post_max_size": settings.postMaxSize = val
            case "max_execution_time": settings.maxExecutionTime = val
            case "display_errors": settings.displayErrors = parseBool(val)
            case "display_startup_errors": settings.displayStartupErrors = parseBool(val)
            case "error_reporting": settings.errorReporting = val
            case "date.timezone": settings.timezone = val
            case "opcache.enable": settings.opcacheEnable = parseBool(val)
            default: break
            }
        }
        return settings
    }

    static func apply(_ settings: PHPIniSettings, to content: String) -> String {
        let updates: [(key: String, value: String)] = [
            ("memory_limit", settings.memoryLimit),
            ("upload_max_filesize", settings.uploadMaxFilesize),
            ("post_max_size", settings.postMaxSize),
            ("max_execution_time", settings.maxExecutionTime),
            ("display_errors", settings.displayErrors ? "On" : "Off"),
            ("display_startup_errors", settings.displayStartupErrors ? "On" : "Off"),
            ("error_reporting", settings.errorReporting),
            ("date.timezone", "\"\(settings.timezone)\""),
            ("opcache.enable", settings.opcacheEnable ? "1" : "0")
        ]

        var lines = content.components(separatedBy: .newlines)
        var seen = Set<String>()

        for i in lines.indices {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix(";") || trimmed.hasPrefix("#") || trimmed.hasPrefix("[") {
                continue
            }
            guard let eqIndex = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eqIndex].trimmingCharacters(in: .whitespaces).lowercased()
            if let match = updates.first(where: { $0.key == key }) {
                lines[i] = "\(match.key) = \(match.value)"
                seen.insert(key)
            }
        }

        for update in updates where !seen.contains(update.key) {
            lines.append("\(update.key) = \(update.value)")
        }

        return lines.joined(separator: "\n")
    }

    private static func parseBool(_ value: String) -> Bool {
        let lower = value.lowercased()
        return lower == "1" || lower == "on" || lower == "true" || lower == "yes"
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(fraction)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Handled by async download(for:)
    }
}
