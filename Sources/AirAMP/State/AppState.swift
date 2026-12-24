import Foundation
import SwiftUI
import AppKit

@MainActor
final class AppState: ObservableObject {
    let layout: DirectoryLayout
    let phpManager: PHPManager
    let apacheManager: ApacheManager
    let databaseManager: DatabaseManager

    // Navigation & UI
    @Published var selectedTab: AppTab = .dashboard
    @Published var errorMessage: String?
    @Published var statusBanner: String?

    // Persistent Configuration
    @Published var config: AppConfig

    // Service States
    @Published var webState: ServiceState = .stopped
    @Published var dbState: ServiceState = .stopped

    // PHP Versions
    @Published var installedPHPs: [InstalledPHPVersion] = []
    @Published var remotePHPs: [RemotePHPVersion] = []
    @Published var isLoadingRemoteCatalog = false
    @Published var remoteCatalogError: String?
    @Published var installingPHPVersionID: String?
    @Published var phpInstallProgress: Double = 0
    @Published var phpInstallStatus: String = ""

    // Database
    @Published var detectedDatabase: DetectedDatabaseBinary?
    @Published var databases: [String] = []
    @Published var isPhpMyAdminInstalled = false
    @Published var isInstallingDB = false
    @Published var dbInstallProgress: Double = 0
    @Published var dbInstallStatus: String = ""
    @Published var isInstallingPhpMyAdmin = false
    @Published var pmaInstallProgress: Double = 0
    @Published var pmaInstallStatus: String = ""

    // Hosts & Permissions
    @Published var missingHostnames: [String] = []
    @Published var blockedPermissionPath: String?

    // Health monitor & periodic catalog refresh timers
    private var healthTimer: Timer?
    private var catalogRefreshTimer: Timer?

    init(layout: DirectoryLayout = DirectoryLayout()) {
        self.layout = layout
        self.phpManager = PHPManager(layout: layout)
        self.apacheManager = ApacheManager(layout: layout, phpManager: phpManager)
        self.databaseManager = DatabaseManager(layout: layout)

        try? layout.ensureDirectories()
        self.config = Self.loadConfig(layout: layout)
        try? layout.scaffoldDefaultFiles(config: self.config)

        self.detectedDatabase = databaseManager.detectBinary(customBinDir: config.customMySQLBinDir)
        self.isPhpMyAdminInstalled = databaseManager.isPhpMyAdminInstalled
        self.missingHostnames = HostsFileManager.missingHostnames(from: config.virtualHosts)

        startHealthMonitor()
        startCatalogRefreshTimer()

        Task {
            await checkDocumentRootPermissions()
            if await databaseManager.installBundledPhpMyAdminIfNeeded(config: config) {
                isPhpMyAdminInstalled = databaseManager.isPhpMyAdminInstalled
            }
            await refreshInstalledPHPs()
            await refreshCatalogIfNeeded()
            if config.autoUpdatePHP && !availablePHPUpdates.isEmpty {
                await updateAllManagedPHPs()
            }
            if config.autoStartServers {
                await startAllServers()
            }
        }
    }

    // MARK: - Computed Helpers

    var activePHP: InstalledPHPVersion? {
        if let id = config.activePHPVersionID,
           let match = installedPHPs.first(where: { $0.id == id }) {
            return match
        }
        return installedPHPs.first
    }

    var isAnyServerRunning: Bool {
        webState == .running || dbState == .running
    }

    var overallState: ServiceState {
        if webState == .starting || dbState == .starting { return .starting }
        if webState == .stopping || dbState == .stopping { return .stopping }
        if webState == .running { return .running }
        if webState == .error || dbState == .error { return .error }
        return .stopped
    }

    var defaultSiteURL: URL? {
        if config.httpPort == 80 {
            return URL(string: "http://localhost/")
        }
        return URL(string: "http://localhost:\(config.httpPort)/")
    }

    var webStartURL: URL? {
        if config.httpPort == 80 {
            return URL(string: "http://localhost/_airamp/")
        }
        return URL(string: "http://localhost:\(config.httpPort)/_airamp/")
    }

    var phpInfoURL: URL? {
        if config.httpPort == 80 {
            return URL(string: "http://localhost/_airamp/phpinfo.php")
        }
        return URL(string: "http://localhost:\(config.httpPort)/_airamp/phpinfo.php")
    }

    var phpMyAdminURL: URL? {
        let path = isPhpMyAdminInstalled ? "/phpMyAdmin/" : "/_airamp/db.php"
        if config.httpPort == 80 {
            return URL(string: "http://localhost\(path)")
        }
        return URL(string: "http://localhost:\(config.httpPort)\(path)")
    }

    // MARK: - Persistence

    nonisolated static func loadConfig(layout: DirectoryLayout) -> AppConfig {
        if let data = try? Data(contentsOf: layout.configFile),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            return decoded
        }
        return AppConfig.makeDefault(documentRoot: layout.defaultHtdocs.path)
    }

    func saveConfig() {
        do {
            try layout.ensureDirectories()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: layout.configFile, options: .atomic)
            try layout.scaffoldDefaultFiles(config: config)
            missingHostnames = HostsFileManager.missingHostnames(from: config.virtualHosts)
        } catch {
            errorMessage = "Failed to save configuration: \(error.localizedDescription)"
        }
    }

    // MARK: - Server Lifecycle

    func toggleAllServers() async {
        if webState == .running || webState == .starting || dbState == .running {
            await stopAllServers()
        } else {
            await startAllServers()
        }
    }

    func startAllServers() async {
        errorMessage = nil
        await startWebServer()
        if config.autoStartDatabase && detectedDatabase != nil {
            await startDatabaseServer()
        }
        if webState == .running && config.openWebStartOnStart, let url = webStartURL {
            NSWorkspace.shared.open(url)
        }
    }

    func stopAllServers() async {
        await stopWebServer()
        await stopDatabaseServer()
    }

    func startWebServer() async {
        guard webState != .starting else { return }
        webState = .starting
        errorMessage = nil
        blockedPermissionPath = nil
        saveConfig()

        // Proactively probe all document roots from the GUI app process so macOS triggers
        // the native Desktop/Documents/Downloads permission prompt before Apache starts.
        await checkDocumentRootPermissions()
        if !isPhpMyAdminInstalled {
            if await databaseManager.installBundledPhpMyAdminIfNeeded(config: config) {
                isPhpMyAdminInstalled = databaseManager.isPhpMyAdminInstalled
            }
        }

        do {
            try await apacheManager.start(config: config, installedPHPs: installedPHPs)
            webState = .running
            showToast("Web server started on port \(config.httpPort)")
        } catch {
            webState = .error
            errorMessage = error.localizedDescription
            layout.appendAppLog("Web server error: \(error.localizedDescription)")
        }
    }

    func setDocumentRoot(_ path: String) async {
        config.documentRoot = path
        saveConfig()
        let allowed = await requestFolderAccess(for: path)
        if allowed {
            showToast("Document Root updated")
        }
        await restartWebServerIfRunning()
    }

    @discardableResult
    func requestFolderAccess(for rawPath: String) async -> Bool {
        let resolved = URL(fileURLWithPath: rawPath).resolvingSymlinksInPath().path
        let fm = FileManager.default

        // 1. Touch directory + sample file directly from AirAMP's GUI process so macOS
        // immediately shows the native Desktop / Documents / Downloads / Removable Volume prompt.
        let entries = (try? fm.contentsOfDirectory(atPath: resolved)) ?? []
        let probeCandidates = [".htaccess", "index.php", "index.html", "index.htm"] + entries.prefix(5)
        for name in probeCandidates {
            let candidate = (resolved as NSString).appendingPathComponent(name)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate, isDirectory: &isDir), !isDir.boolValue {
                _ = try? Data(contentsOf: URL(fileURLWithPath: candidate), options: .mappedIfSafe).prefix(64)
                break
            }
        }

        // 2. Verify a child process (just like bundled airamp-httpd / php-fpm) can read the folder.
        if let res = try? await ProcessRunner.run(executable: "/bin/ls", arguments: ["-A", resolved]),
           !res.succeeded {
            blockedPermissionPath = resolved
            layout.appendAppLog("macOS Privacy (TCC) blocked child access to \(resolved): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
            return false
        }

        if blockedPermissionPath == resolved {
            blockedPermissionPath = nil
        }
        return true
    }

    func checkDocumentRootPermissions() async {
        var paths = [config.documentRoot]
        for site in config.virtualHosts where site.isEnabled {
            paths.append(site.documentRoot)
        }
        blockedPermissionPath = nil

        for rawPath in paths {
            let ok = await requestFolderAccess(for: rawPath)
            if !ok {
                return
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }

    func stopWebServer() async {
        guard webState != .stopped else { return }
        webState = .stopping
        await apacheManager.stop()
        webState = .stopped
    }

    func restartWebServerIfRunning() async {
        guard webState == .running else { return }
        await stopWebServer()
        await startWebServer()
    }

    func startDatabaseServer() async {
        guard dbState != .starting else { return }
        detectedDatabase = databaseManager.detectBinary(customBinDir: config.customMySQLBinDir)
        guard detectedDatabase != nil else {
            dbState = .stopped
            return
        }
        dbState = .starting
        do {
            try await databaseManager.start(config: config)
            dbState = .running
            await refreshDatabases()
        } catch {
            dbState = .error
            errorMessage = error.localizedDescription
            layout.appendAppLog("Database error: \(error.localizedDescription)")
        }
    }

    func stopDatabaseServer() async {
        guard dbState != .stopped else { return }
        dbState = .stopping
        await databaseManager.stop()
        dbState = .stopped
        databases = []
    }

    nonisolated func terminateAllSyncIfConfigured() {
        let shouldStop = Self.loadConfig(layout: layout).stopServersOnQuit
        if shouldStop {
            apacheManager.stopSync()
            databaseManager.stopSync()
        }
    }

    // MARK: - PHP Version Management

    func refreshInstalledPHPs() async {
        let discovered = await phpManager.discoverInstalled(customRecords: config.customPHPs)
        installedPHPs = discovered

        // Auto-select first installed PHP if active selection is missing
        if let activeID = config.activePHPVersionID,
           discovered.contains(where: { $0.id == activeID }) {
            // valid
        } else {
            config.activePHPVersionID = discovered.first?.id
            saveConfig()
        }
    }

    func selectActivePHP(_ versionID: String) async {
        guard config.activePHPVersionID != versionID else { return }
        config.activePHPVersionID = versionID
        saveConfig()
        if let v = activePHP {
            showToast("Switched active PHP to \(v.version)")
        }
        await restartWebServerIfRunning()
    }

    func refreshCatalogIfNeeded(force: Bool = false) async {
        if !force && !remotePHPs.isEmpty { return }
        guard !isLoadingRemoteCatalog else { return }
        isLoadingRemoteCatalog = true
        remoteCatalogError = nil
        do {
            remotePHPs = try await phpManager.fetchRemoteCatalog()
        } catch {
            remoteCatalogError = error.localizedDescription
        }
        isLoadingRemoteCatalog = false
    }

    func installRemotePHP(_ remote: RemotePHPVersion) async {
        guard installingPHPVersionID == nil else { return }
        installingPHPVersionID = remote.id
        phpInstallProgress = 0.02
        phpInstallStatus = "Preparing PHP \(remote.version)…"
        errorMessage = nil

        do {
            let installed = try await phpManager.installRemoteVersion(remote) { [weak self] progress, status in
                Task { @MainActor in
                    self?.phpInstallProgress = progress
                    self?.phpInstallStatus = status
                }
            }
            await refreshInstalledPHPs()
            config.activePHPVersionID = installed.id
            saveConfig()
            showToast("Installed and activated PHP \(installed.version)")
            await restartWebServerIfRunning()
        } catch {
            errorMessage = error.localizedDescription
            layout.appendAppLog("PHP install error: \(error.localizedDescription)")
        }

        installingPHPVersionID = nil
        phpInstallProgress = 0
        phpInstallStatus = ""
    }

    func availableUpdate(for installed: InstalledPHPVersion) -> RemotePHPVersion? {
        PHPManager.latestPatchUpdate(for: installed, in: remotePHPs)
    }

    var availablePHPUpdates: [(installed: InstalledPHPVersion, target: RemotePHPVersion)] {
        installedPHPs.compactMap { installed in
            guard let target = availableUpdate(for: installed) else { return nil }
            return (installed, target)
        }
    }

    func updateManagedPHP(from oldVersion: InstalledPHPVersion, to target: RemotePHPVersion) async {
        guard installingPHPVersionID == nil else { return }
        installingPHPVersionID = target.id
        phpInstallProgress = 0.02
        phpInstallStatus = "Updating PHP \(oldVersion.version) → \(target.version)…"
        errorMessage = nil

        let wasActive = (config.activePHPVersionID == oldVersion.id)
        let wasLinkedToTerminal = oldVersion.hasCLI && phpManager.isTerminalSymlinkPointing(to: oldVersion.cliPath)
        let wasRunning = (webState == .running)

        do {
            let newInstalled = try await phpManager.installRemoteVersion(target) { [weak self] progress, status in
                Task { @MainActor in
                    self?.phpInstallProgress = progress
                    self?.phpInstallStatus = status
                }
            }

            // Preserve custom php.ini settings from old patch version
            phpManager.copyIniIfPresent(fromVersionID: oldVersion.id, toVersionID: newInstalled.id)

            // Migrate active selection & any virtual hosts pinned to old patch
            if wasActive {
                config.activePHPVersionID = newInstalled.id
            }
            for i in config.virtualHosts.indices where config.virtualHosts[i].phpVersionID == oldVersion.id {
                config.virtualHosts[i].phpVersionID = newInstalled.id
            }
            if wasLinkedToTerminal && newInstalled.hasCLI {
                _ = try? phpManager.linkCLIToUserLocalBin(newInstalled)
            }

            // Stop web server briefly before removing old binaries if active
            if wasRunning {
                await stopWebServer()
            }
            try? phpManager.uninstallManagedVersion(oldVersion)

            saveConfig()
            await refreshInstalledPHPs()

            if wasRunning {
                await startWebServer()
            }
            showToast("Updated PHP \(oldVersion.version) → \(newInstalled.version)")
            layout.appendAppLog("Auto-migrated PHP \(oldVersion.version) to \(newInstalled.version)")
        } catch {
            errorMessage = error.localizedDescription
            layout.appendAppLog("PHP update error: \(error.localizedDescription)")
        }

        installingPHPVersionID = nil
        phpInstallProgress = 0
        phpInstallStatus = ""
    }

    func updateAllManagedPHPs() async {
        let pending = availablePHPUpdates
        guard !pending.isEmpty else { return }
        for pair in pending {
            await updateManagedPHP(from: pair.installed, to: pair.target)
        }
    }

    func uninstallPHP(_ version: InstalledPHPVersion) async {
        do {
            if version.source == .managed {
                let wasRunning = webState == .running
                if wasRunning { await stopWebServer() }
                try phpManager.uninstallManagedVersion(version)
                if config.activePHPVersionID == version.id {
                    config.activePHPVersionID = nil
                }
                // Reset any vhosts pinned to this version back to Global Default
                for i in config.virtualHosts.indices where config.virtualHosts[i].phpVersionID == version.id {
                    config.virtualHosts[i].phpVersionID = nil
                }
                saveConfig()
                await refreshInstalledPHPs()
                if wasRunning { await startWebServer() }
                showToast("Removed PHP \(version.version)")
            } else if version.source == .custom {
                config.customPHPs.removeAll { $0.id == version.id }
                if config.activePHPVersionID == version.id {
                    config.activePHPVersionID = nil
                }
                saveConfig()
                await refreshInstalledPHPs()
                await restartWebServerIfRunning()
                showToast("Removed custom PHP entry")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addCustomPHP(label: String, cliPath: String, fpmPath: String?) async {
        let record = CustomPHPRecord(
            id: "custom-\(UUID().uuidString.prefix(8))",
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            cliPath: cliPath.trimmingCharacters(in: .whitespacesAndNewlines),
            fpmPath: fpmPath?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        )
        config.customPHPs.append(record)
        saveConfig()
        await refreshInstalledPHPs()
        showToast("Added custom PHP binary")
    }

    func linkActivePHPToTerminal() {
        guard let activePHP else { return }
        do {
            let linkPath = try phpManager.linkCLIToUserLocalBin(activePHP)
            showToast("Linked \(linkPath) → PHP \(activePHP.version)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Virtual Hosts (Unlimited!)

    func upsertSite(_ site: VirtualHost) async {
        if let idx = config.virtualHosts.firstIndex(where: { $0.id == site.id }) {
            config.virtualHosts[idx] = site
        } else {
            config.virtualHosts.append(site)
        }
        saveConfig()
        _ = await requestFolderAccess(for: site.documentRoot)
        await restartWebServerIfRunning()
    }

    func deleteSite(_ site: VirtualHost) async {
        config.virtualHosts.removeAll { $0.id == site.id }
        saveConfig()
        await restartWebServerIfRunning()
    }

    func syncHostsFile() async {
        do {
            try await HostsFileManager.syncHostsFile(for: config.virtualHosts)
            missingHostnames = HostsFileManager.missingHostnames(from: config.virtualHosts)
            showToast("/etc/hosts updated successfully")
            layout.appendAppLog("Synced /etc/hosts with custom site domains")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Database Operations

    func refreshDatabaseState() async {
        detectedDatabase = databaseManager.detectBinary(customBinDir: config.customMySQLBinDir)
        isPhpMyAdminInstalled = databaseManager.isPhpMyAdminInstalled
        if dbState == .running {
            await refreshDatabases()
        }
    }

    func refreshDatabases() async {
        do {
            databases = try await databaseManager.listDatabases(config: config)
        } catch {
            // Silently ignore if still warming up
        }
    }

    func createDatabase(named name: String) async {
        do {
            try await databaseManager.createDatabase(named: name, config: config)
            await refreshDatabases()
            showToast("Created database '\(name)'")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dropDatabase(named name: String) async {
        do {
            try await databaseManager.dropDatabase(named: name, config: config)
            await refreshDatabases()
            showToast("Deleted database '\(name)'")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func installPhpMyAdmin() async {
        guard !isInstallingPhpMyAdmin else { return }
        isInstallingPhpMyAdmin = true
        pmaInstallProgress = 0.02
        pmaInstallStatus = "Preparing phpMyAdmin download…"
        errorMessage = nil
        do {
            try await databaseManager.installPhpMyAdmin(config: config) { [weak self] progress, status in
                Task { @MainActor in
                    self?.pmaInstallProgress = progress
                    self?.pmaInstallStatus = status
                }
            }
            isPhpMyAdminInstalled = true
            try? layout.scaffoldDefaultFiles(config: config)
            showToast("phpMyAdmin installed and configured!")
        } catch {
            errorMessage = error.localizedDescription
        }
        isInstallingPhpMyAdmin = false
        pmaInstallProgress = 0
        pmaInstallStatus = ""
    }

    func installPortableMySQL() async {
        guard !isInstallingDB else { return }
        isInstallingDB = true
        dbInstallProgress = 0.02
        dbInstallStatus = "Starting MySQL Community Server download…"
        errorMessage = nil

        do {
            try await databaseManager.installPortableMySQL { [weak self] progress, status in
                Task { @MainActor in
                    self?.dbInstallProgress = progress
                    self?.dbInstallStatus = status
                }
            }
            detectedDatabase = databaseManager.detectBinary(customBinDir: config.customMySQLBinDir)
            showToast("MySQL Community Server installed!")
            if webState == .running {
                await startDatabaseServer()
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isInstallingDB = false
        dbInstallProgress = 0
        dbInstallStatus = ""
    }

    // MARK: - Presets & Utilities

    func applyMAMPDefaultPorts() async {
        config.httpPort = 8888
        config.httpsPort = 8443
        config.mysqlPort = 8889
        saveConfig()
        showToast("Applied MAMP default ports (8888 / 8443 / 8889)")
        await restartWebServerIfRunning()
        if dbState == .running {
            await stopDatabaseServer()
            await startDatabaseServer()
        }
    }

    func applyDevPorts() async {
        config.httpPort = 8080
        config.httpsPort = 8443
        config.mysqlPort = 3306
        saveConfig()
        showToast("Applied Dev ports (8080 / 8443 / 3306)")
        await restartWebServerIfRunning()
        if dbState == .running {
            await stopDatabaseServer()
            await startDatabaseServer()
        }
    }

    func openInBrowser(_ url: URL?) {
        guard let url else { return }
        NSWorkspace.shared.open(url)
    }

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func showToast(_ message: String) {
        statusBanner = message
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if statusBanner == message {
                statusBanner = nil
            }
        }
    }

    private func startCatalogRefreshTimer() {
        // Refresh the live StaticPHP catalog every 12 hours while AirAMP stays open in the menu bar
        catalogRefreshTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.refreshCatalogIfNeeded(force: true)
                if self.config.autoUpdatePHP && !self.availablePHPUpdates.isEmpty && self.installingPHPVersionID == nil {
                    await self.updateAllManagedPHPs()
                }
            }
        }
    }

    private func startHealthMonitor() {
        healthTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.webState == .running && !self.apacheManager.isRunning {
                    self.webState = .stopped
                }
                if self.dbState == .running && !self.databaseManager.isRunning {
                    self.dbState = .stopped
                }
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
