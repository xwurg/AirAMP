import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var appState: AppState

    @State private var httpPortText = ""
    @State private var httpsPortText = ""
    @State private var mysqlPortText = ""
    @State private var mysqlPassword = ""
    @State private var showPassword = false

    private var hasUnsavedPortChanges: Bool {
        httpPortText != appState.config.httpPort.portString
            || httpsPortText != appState.config.httpsPort.portString
            || mysqlPortText != appState.config.mysqlPort.portString
            || mysqlPassword != appState.config.mysqlRootPassword
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                portsAndSSLSection
                startupBehaviorSection
                filesAndPathsSection
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .onAppear { syncFields() }
        .onChange(of: appState.config.httpPort) { _, _ in syncFields() }
        .onChange(of: appState.config.httpsPort) { _, _ in syncFields() }
        .onChange(of: appState.config.mysqlPort) { _, _ in syncFields() }
    }

    // MARK: - 1. Ports & Local HTTPS

    private var portsAndSSLSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ports & Security")
                        .font(.headline)
                    Text("Use ports 1024 or higher to run completely without admin passwords.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("MAMP (8888 / 8889)") {
                            Task {
                                await appState.applyMAMPDefaultPorts()
                                syncFields()
                            }
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)

                        Button("Dev (8080 / 3306)") {
                            Task {
                                await appState.applyDevPorts()
                                syncFields()
                            }
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)
                    }
                }
            }

            // Friendly 3-column visible port input fields
            HStack(spacing: 14) {
                portFieldCard(
                    title: "Apache HTTP",
                    icon: "globe",
                    hint: "Default 8888",
                    text: $httpPortText
                )
                portFieldCard(
                    title: "Apache HTTPS",
                    icon: "lock.shield",
                    hint: "Default 8443",
                    text: $httpsPortText
                )
                portFieldCard(
                    title: "MySQL / MariaDB",
                    icon: "cylinder",
                    hint: "Default 8889",
                    text: $mysqlPortText
                )
            }

            Divider().opacity(0.45)

            // Local HTTPS toggle row
            HStack(spacing: 14) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enable Local HTTPS (SSL)")
                        .font(.callout.weight(.medium))
                    Text("Automatically generates a local self-signed certificate for localhost and all your virtual hosts.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appState.config.enableSSL },
                    set: { val in
                        appState.config.enableSSL = val
                        appState.saveConfig()
                        Task { await appState.restartWebServerIfRunning() }
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            Divider().opacity(0.45)

            // MySQL Root Password + Apply action
            HStack(spacing: 14) {
                Image(systemName: "key.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Database Root Password")
                        .font(.callout.weight(.medium))
                    Text("Default MAMP credential is \"root\"")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Group {
                        if showPassword {
                            TextField("Password", text: $mysqlPassword)
                        } else {
                            SecureField("Password", text: $mysqlPassword)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.callout.monospaced())
                    .frame(width: 120)

                    Button {
                        showPassword.toggle()
                    } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(showPassword ? "Hide Password" : "Show Password")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .aerialWell(cornerRadius: 10)

                Button("Apply & Restart") {
                    applyPorts()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
                .tint(hasUnsavedPortChanges ? .blue : .accentColor)
            }
        }
        .padding(20)
        .aerialSurface(cornerRadius: 20)
    }

    private func portFieldCard(title: String, icon: String, hint: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            TextField(hint, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .aerialWell(cornerRadius: 11)

            Text(hint)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 2. Startup & Shutdown Behavior

    private var startupBehaviorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Startup & Shutdown")
                .font(.headline)

            VStack(spacing: 0) {
                friendlyToggleRow(
                    icon: "bolt.circle",
                    title: "Start servers when AirAMP opens",
                    subtitle: "Automatically bring up Apache and PHP-FPM on launch.",
                    isOn: binding(\.autoStartServers)
                )
                Divider().opacity(0.45).padding(.vertical, 10)
                friendlyToggleRow(
                    icon: "cylinder.split.1x2",
                    title: "Start Database alongside Web Server",
                    subtitle: "Launch MySQL / MariaDB whenever you click Start Stack.",
                    isOn: binding(\.autoStartDatabase)
                )
                Divider().opacity(0.45).padding(.vertical, 10)
                friendlyToggleRow(
                    icon: "safari",
                    title: "Open WebStart page on startup",
                    subtitle: "Launch localhost WebStart in your default browser once servers are ready.",
                    isOn: binding(\.openWebStartOnStart)
                )
                Divider().opacity(0.45).padding(.vertical, 10)
                friendlyToggleRow(
                    icon: "arrow.triangle.2.circlepath.circle",
                    title: "Auto-update PHP patch releases",
                    subtitle: "Keep installed PHP branches on their latest patch (e.g. 8.5.14 → 8.5.15) while preserving php.ini and site assignments.",
                    isOn: binding(\.autoUpdatePHP)
                )
                Divider().opacity(0.45).padding(.vertical, 10)
                friendlyToggleRow(
                    icon: "power.circle",
                    title: "Stop all servers cleanly on quit",
                    subtitle: "Gracefully shut down Apache, PHP-FPM, and MySQL when exiting AirAMP.",
                    isOn: binding(\.stopServersOnQuit)
                )
            }
        }
        .padding(20)
        .aerialSurface(cornerRadius: 20)
    }

    private func friendlyToggleRow(icon: String, title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }

    // MARK: - 3. Files & Paths

    private var filesAndPathsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Storage & Paths")
                .font(.headline)

            VStack(spacing: 0) {
                pathRow(
                    icon: "folder",
                    title: "AirAMP Data Folder",
                    value: appState.layout.baseDir.path
                ) {
                    Button("Open in Finder") {
                        appState.revealInFinder(appState.layout.baseDir.path)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }

                Divider().opacity(0.45).padding(.vertical, 10)

                pathRow(
                    icon: "doc.text",
                    title: "Generated Apache Config",
                    value: appState.layout.httpdConf.path
                ) {
                    Button("Reveal httpd.conf") {
                        NSWorkspace.shared.activateFileViewerSelecting([appState.layout.httpdConf])
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }

                Divider().opacity(0.45).padding(.vertical, 10)

                pathRow(
                    icon: "cylinder",
                    title: "Custom MySQL / MariaDB Directory",
                    value: appState.config.customMySQLBinDir ?? "Auto-detected (Managed / Homebrew / System)"
                ) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            Button("Choose…") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = false
                                panel.canChooseDirectories = true
                                if panel.runModal() == .OK, let url = panel.url {
                                    appState.config.customMySQLBinDir = url.path
                                    appState.saveConfig()
                                    Task { await appState.refreshDatabaseState() }
                                }
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)

                            if appState.config.customMySQLBinDir != nil {
                                Button("Clear") {
                                    appState.config.customMySQLBinDir = nil
                                    appState.saveConfig()
                                    Task { await appState.refreshDatabaseState() }
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.capsule)
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .aerialSurface(cornerRadius: 20)
    }

    private func pathRow<Action: View>(
        icon: String,
        title: String,
        value: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(value)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 12)
            action()
                .controlSize(.regular)
        }
    }

    // MARK: - Helpers

    private func syncFields() {
        httpPortText = appState.config.httpPort.portString
        httpsPortText = appState.config.httpsPort.portString
        mysqlPortText = appState.config.mysqlPort.portString
        mysqlPassword = appState.config.mysqlRootPassword
    }

    private func applyPorts() {
        let http = Int(httpPortText.trimmingCharacters(in: .whitespaces)) ?? appState.config.httpPort
        let https = Int(httpsPortText.trimmingCharacters(in: .whitespaces)) ?? appState.config.httpsPort
        let mysql = Int(mysqlPortText.trimmingCharacters(in: .whitespaces)) ?? appState.config.mysqlPort

        guard (1...65535).contains(http), (1...65535).contains(https), (1...65535).contains(mysql) else {
            appState.errorMessage = "Ports must be between 1 and 65535."
            return
        }

        appState.config.httpPort = http
        appState.config.httpsPort = https
        appState.config.mysqlPort = mysql
        appState.config.mysqlRootPassword = mysqlPassword
        appState.saveConfig()
        appState.showToast("Settings saved")

        Task {
            await appState.restartWebServerIfRunning()
            if appState.dbState == .running {
                await appState.stopDatabaseServer()
                await appState.startDatabaseServer()
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<AppConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { appState.config[keyPath: keyPath] },
            set: { newValue in
                appState.config[keyPath: keyPath] = newValue
                appState.saveConfig()
            }
        )
    }
}
