import SwiftUI
import AppKit

struct DashboardView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                heroSection

                if appState.installedPHPs.isEmpty {
                    noPHPCallout
                }

                if let blockedPath = appState.blockedPermissionPath {
                    permissionCallout(path: blockedPath)
                }

                phpRuntimeSection

                HStack(spacing: 16) {
                    apacheTile
                    databaseTile
                }

                workspaceAndPortsSection
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
    }

    // MARK: - Open Aerial Hero (Floats directly on the translucent canvas)

    private var heroSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(appState.overallState.color)
                            .frame(width: 10, height: 10)
                            .shadow(color: appState.webState == .running ? .green.opacity(0.75) : .clear, radius: 6)

                        Text(heroTitle)
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .contentTransition(.interpolate)
                    }

                    Text(heroSubtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Sculptural Liquid Glass Power Pill
                Button {
                    Task { await appState.toggleAllServers() }
                } label: {
                    HStack(spacing: 8) {
                        if appState.webState == .starting || appState.webState == .stopping {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: appState.isAnyServerRunning ? "stop.fill" : "power")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(appState.isAnyServerRunning ? "Stop Stack" : "Start Stack")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(appState.isAnyServerRunning ? .red : .green)
                .disabled(appState.webState == .starting || appState.webState == .stopping)
            }

            // Floating Liquid Glass Quick Actions Dock
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        appState.openInBrowser(appState.webStartURL)
                    } label: {
                        Label("WebStart", systemImage: "safari")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.webState != .running)

                    Button {
                        appState.openInBrowser(appState.defaultSiteURL)
                    } label: {
                        Label("Open Site", systemImage: "arrow.up.right.square")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.webState != .running)

                    Button {
                        appState.openInBrowser(appState.phpInfoURL)
                    } label: {
                        Label("phpinfo()", systemImage: "info.circle")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.webState != .running || appState.activePHP == nil)

                    Button {
                        appState.openInBrowser(appState.phpMyAdminURL)
                    } label: {
                        Label("phpMyAdmin", systemImage: "tablecells")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.webState != .running)

                    Button {
                        appState.revealInFinder(appState.config.documentRoot)
                    } label: {
                        Label("htdocs", systemImage: "folder")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)

                    Spacer(minLength: 0)
                }
            }
            .controlSize(.regular)
        }
        .padding(.vertical, 4)
    }

    private var heroTitle: String {
        switch appState.webState {
        case .running: return "Stack Running"
        case .starting: return "Starting Stack…"
        case .stopping: return "Stopping Stack…"
        case .error: return "Attention Needed"
        case .stopped: return "Ready to Launch"
        }
    }

    private var heroSubtitle: String {
        let phpDesc = appState.activePHP.map { "PHP \($0.version)" } ?? "No PHP installed"
        let dbDesc = appState.dbState == .running ? "DB :\(appState.config.mysqlPort.portString)" : "DB idle"
        let siteCount = appState.config.virtualHosts.count
        let siteWord = siteCount == 1 ? "site" : "sites"
        return "Apache :\(appState.config.httpPort.portString)  ·  \(phpDesc)  ·  \(dbDesc)  ·  \(siteCount) \(siteWord)"
    }

    // MARK: - No PHP Callout

    private var noPHPCallout: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("Install your first PHP runtime")
                    .font(.headline)
                Text("Download any version (7.4 – 8.5+) in one click — self-contained with 50+ extensions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Browse PHP Versions") {
                appState.selectedTab = .php
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(.blue)
        }
        .padding(18)
        .aerialSurface(cornerRadius: 20, tint: .blue)
    }

    // MARK: - macOS Folder Permission Callout

    private func permissionCallout(path: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text("macOS blocked Apache from reading this folder")
                    .font(.headline)
                Text("Grant AirAMP access in Privacy & Security → Files & Folders (or Full Disk Access), or store projects outside Desktop/Documents (e.g. ~/Sites). Blocked: \(path)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            Spacer()
            HStack(spacing: 8) {
                Button("Re-check") {
                    Task {
                        await appState.checkDocumentRootPermissions()
                        if appState.blockedPermissionPath == nil {
                            await appState.restartWebServerIfRunning()
                        }
                    }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)

                Button("Privacy Settings…") {
                    appState.openPrivacySettings()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(.orange)
            }
        }
        .padding(18)
        .aerialSurface(cornerRadius: 20, tint: .orange)
    }

    // MARK: - PHP Runtime Section

    private var phpRuntimeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("PHP Runtime")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    appState.selectedTab = .php
                } label: {
                    HStack(spacing: 4) {
                        Text("Manage Versions")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                if appState.installedPHPs.isEmpty {
                    Text("No PHP versions installed yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    PHPSelectorPill(
                        selected: appState.activePHP,
                        installed: appState.installedPHPs,
                        onSelect: { selectedID in
                            if let selectedID {
                                Task { await appState.selectActivePHP(selectedID) }
                            }
                        },
                        onManageTapped: {
                            appState.selectedTab = .php
                        }
                    )

                    if let active = appState.activePHP {
                        HStack(spacing: 6) {
                            if active.hasFPM { AerialTag(text: "FPM", tint: .blue) }
                            if active.hasCLI { AerialTag(text: "CLI", tint: .purple) }
                        }

                        Spacer()

                        if active.hasCLI {
                            Button {
                                appState.linkActivePHPToTerminal()
                            } label: {
                                Label("Use in Terminal", systemImage: "terminal")
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .controlSize(.regular)
                            .help("Symlinks ~/.local/bin/php to PHP \(active.version)")
                        }
                    }
                }
            }
        }
        .padding(18)
        .aerialSurface(cornerRadius: 20)
    }

    // MARK: - Services Row (Smooth native toggles — zero clunky buttons)

    private var apacheTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Label("Apache", systemImage: "network")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appState.webState == .running || appState.webState == .starting },
                    set: { turnOn in
                        Task {
                            if turnOn {
                                await appState.startWebServer()
                            } else {
                                await appState.stopWebServer()
                            }
                        }
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(appState.webState == .starting || appState.webState == .stopping)
            }

            Text("Bundled Apache 2.4 with isolated multi-PHP FPM routing")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 8) {
                AerialTag(text: "HTTP :\(appState.config.httpPort.portString)", tint: .secondary)
                if appState.config.enableSSL {
                    AerialTag(text: "HTTPS :\(appState.config.httpsPort.portString)", tint: .secondary)
                }
                Spacer()
                AerialStatusIndicator(state: appState.webState)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aerialSurface(cornerRadius: 20, tint: appState.webState == .running ? .green : nil)
    }

    private var databaseTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Label(appState.detectedDatabase?.kind.rawValue ?? "Database", systemImage: "cylinder.split.1x2")
                    .font(.headline)
                Spacer()
                if appState.detectedDatabase == nil {
                    Button("Set Up") {
                        appState.selectedTab = .database
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                } else {
                    Toggle("", isOn: Binding(
                        get: { appState.dbState == .running || appState.dbState == .starting },
                        set: { turnOn in
                            Task {
                                if turnOn {
                                    await appState.startDatabaseServer()
                                } else {
                                    await appState.stopDatabaseServer()
                                }
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(appState.dbState == .starting || appState.dbState == .stopping)
                }
            }

            if let detected = appState.detectedDatabase {
                Text("\(detected.sourceLabel) · user root · password \(appState.config.mysqlRootPassword)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Text("Install portable MySQL in one click or use built-in SQLite")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                AerialTag(text: "Port :\(appState.config.mysqlPort.portString)", tint: .secondary)
                Spacer()
                AerialStatusIndicator(state: appState.dbState)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aerialSurface(cornerRadius: 20, tint: appState.dbState == .running ? .green : nil)
    }

    // MARK: - Workspace & Ports Strip

    private var workspaceAndPortsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Document Root & Ports")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("MAMP Defaults (8888 / 8443 / 8889)") {
                        Task { await appState.applyMAMPDefaultPorts() }
                    }
                    Button("Dev Ports (8080 / 8443 / 3306)") {
                        Task { await appState.applyDevPorts() }
                    }
                    Divider()
                    Button("Configure Ports in Settings…") {
                        appState.selectedTab = .settings
                    }
                } label: {
                    Label("Port Presets", systemImage: "slider.horizontal.3")
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
                .fixedSize(horizontal: true, vertical: false)
            }

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(appState.config.documentRoot)
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button {
                        appState.revealInFinder(appState.config.documentRoot)
                    } label: {
                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .aerialWell(cornerRadius: 12)

                Button("Choose…") {
                    chooseDocumentRoot()
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(18)
        .aerialSurface(cornerRadius: 20)
    }

    private func chooseDocumentRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: appState.config.documentRoot)
        panel.prompt = "Select Document Root"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await appState.setDocumentRoot(url.path) }
        }
    }
}
