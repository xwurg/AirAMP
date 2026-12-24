import SwiftUI
import AppKit

struct DatabaseView: View {
    @EnvironmentObject var appState: AppState
    @State private var newDBName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if appState.isInstallingDB {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(appState.dbInstallStatus)
                                .font(.callout.weight(.medium))
                            Spacer()
                            Text("\(Int(appState.dbInstallProgress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: appState.dbInstallProgress)
                    }
                    .padding(16)
                    .aerialSurface(cornerRadius: 18, tint: .blue)
                }

                if let detected = appState.detectedDatabase {
                    serverStatusCard(detected)
                    connectionAndAdminerRow
                    databasesListCard
                } else {
                    installerCard
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await appState.refreshDatabaseState() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh Database Status")
            }
        }
    }

    private func serverStatusCard(_ detected: DetectedDatabaseBinary) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text("\(detected.kind.rawValue) Server")
                        .font(.headline)
                    AerialStatusIndicator(state: appState.dbState)
                }
                Text("\(detected.sourceLabel) · \(detected.daemonPath)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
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
        .padding(18)
        .aerialSurface(cornerRadius: 20, tint: appState.dbState == .running ? .green : nil)
    }

    private var connectionAndAdminerRow: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Connection")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy .env") {
                        let snippet = """
                        DB_CONNECTION=mysql
                        DB_HOST=127.0.0.1
                        DB_PORT=\(appState.config.mysqlPort.portString)
                        DB_USERNAME=root
                        DB_PASSWORD=\(appState.config.mysqlRootPassword)
                        """
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippet, forType: .string)
                        appState.showToast("Copied database .env snippet")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }

                kvRow("Host", "127.0.0.1")
                kvRow("Port", appState.config.mysqlPort.portString)
                kvRow("User", "root")
                kvRow("Password", appState.config.mysqlRootPassword)
                kvRow("Socket", appState.layout.mysqlSocketFile.path)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .aerialSurface(cornerRadius: 20)

            VStack(alignment: .leading, spacing: 10) {
                Text("phpMyAdmin")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Full-featured MAMP database manager — auto-configured with instant login to your local MySQL server.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if appState.isInstallingPhpMyAdmin {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(appState.pmaInstallStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(appState.pmaInstallProgress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: appState.pmaInstallProgress)
                    }
                    .padding(.top, 4)
                }

                Spacer(minLength: 8)
                if appState.isPhpMyAdminInstalled {
                    Button {
                        appState.openInBrowser(appState.phpMyAdminURL)
                    } label: {
                        Label("Open phpMyAdmin", systemImage: "safari")
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.webState != .running)
                } else {
                    Button {
                        Task { await appState.installPhpMyAdmin() }
                    } label: {
                        if appState.isInstallingPhpMyAdmin {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Install phpMyAdmin", systemImage: "arrow.down.circle")
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.isInstallingPhpMyAdmin)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .aerialSurface(cornerRadius: 20)
        }
    }

    private var databasesListCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Databases (\(String(appState.databases.count)))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 8) {
                    TextField("New database name…", text: $newDBName)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(width: 200)
                        .aerialWell(cornerRadius: 10)
                        .disabled(appState.dbState != .running)

                    Button("Create") {
                        let name = newDBName
                        newDBName = ""
                        Task { await appState.createDatabase(named: name) }
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .disabled(appState.dbState != .running || newDBName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            if appState.dbState != .running {
                Text("Start the database server to browse and manage databases.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else if appState.databases.isEmpty {
                Text("No user databases yet. Create one above to get started.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(appState.databases, id: \.self) { dbName in
                        HStack {
                            Image(systemName: "cylinder")
                                .foregroundStyle(.blue)
                            Text(dbName)
                                .font(.callout.monospaced())
                            Spacer()
                            Button(role: .destructive) {
                                Task { await appState.dropDatabase(named: dbName) }
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .controlSize(.regular)
                        }
                        .padding(.vertical, 8)
                        if dbName != appState.databases.last {
                            Divider().opacity(0.45)
                        }
                    }
                }
            }
        }
        .padding(18)
        .aerialSurface(cornerRadius: 20)
    }

    private var installerCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "cylinder.split.1x2")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("No MySQL or MariaDB Found")
                        .font(.title3.weight(.semibold))
                    Text("Download a portable, isolated MySQL Community Server directly into ~/Library/Application Support/AirAMP — zero Homebrew or system changes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        Task { await appState.installPortableMySQL() }
                    } label: {
                        Label("Install Portable MySQL", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(appState.isInstallingDB)

                    Button("Select Existing Folder…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.prompt = "Select MySQL/MariaDB Directory"
                        if panel.runModal() == .OK, let url = panel.url {
                            appState.config.customMySQLBinDir = url.path
                            appState.saveConfig()
                            Task { await appState.refreshDatabaseState() }
                        }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }
            }

            Text("SQLite works immediately out of the box with every AirAMP PHP version via pdo_sqlite.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(22)
        .aerialSurface(cornerRadius: 22)
    }

    private func kvRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.caption.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}
