import SwiftUI
import AppKit

struct PHPVersionsView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchText = ""
    @State private var showAllPatchVersions = false
    @State private var editingIniFor: InstalledPHPVersion?
    @State private var showingCustomSheet = false

    private var filteredRemotePHPs: [RemotePHPVersion] {
        var list = appState.remotePHPs
        if !showAllPatchVersions {
            var seenMinor = Set<String>()
            list = list.filter { seenMinor.insert($0.minorVersion).inserted }
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { $0.version.lowercased().contains(q) || $0.channel.lowercased().contains(q) }
        }
        return list
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if appState.installingPHPVersionID != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text(appState.phpInstallStatus)
                                .font(.callout.weight(.medium))
                            Spacer()
                            Text("\(Int(appState.phpInstallProgress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: appState.phpInstallProgress)
                            .progressViewStyle(.linear)
                    }
                    .padding(16)
                    .aerialSurface(cornerRadius: 18, tint: .blue)
                }

                // Installed Versions Section
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Installed & Detected (\(String(appState.installedPHPs.count)))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !appState.availablePHPUpdates.isEmpty {
                            Button {
                                Task { await appState.updateAllManagedPHPs() }
                            } label: {
                                Label("Update All (\(String(appState.availablePHPUpdates.count)))", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.glassProminent)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .disabled(appState.installingPHPVersionID != nil)
                        }
                    }

                    if appState.installedPHPs.isEmpty {
                        Text("No PHP versions installed yet. Pick any version below to download & install in one click.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .aerialSurface(cornerRadius: 18)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(appState.installedPHPs) { php in
                                installedPHPRow(php)
                            }
                        }
                    }
                }

                // Online Download Catalog Section
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Available Downloads (\(ProcessRunner.machineArchitecture))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("Self-contained StaticPHP builds bundled with 50+ extensions")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Toggle("All Patch Releases", isOn: $showAllPatchVersions)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.callout)
                        TextField("Filter versions (e.g. 8.5, 8.4, 8.3, 7.4)…", text: $searchText)
                            .textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .aerialWell(cornerRadius: 12)

                    if appState.isLoadingRemoteCatalog {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Fetching available PHP versions…")
                                .foregroundStyle(.secondary)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .aerialSurface(cornerRadius: 18)
                    } else if let err = appState.remoteCatalogError, appState.remotePHPs.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Could not load online PHP catalog", systemImage: "wifi.exclamationmark")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Retry") {
                                Task { await appState.refreshCatalogIfNeeded(force: true) }
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .aerialSurface(cornerRadius: 18, tint: .orange)
                    } else if filteredRemotePHPs.isEmpty {
                        Text("No matching PHP versions found.")
                            .foregroundStyle(.secondary)
                            .padding(12)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 235), spacing: 12)], spacing: 12) {
                            ForEach(filteredRemotePHPs) { remote in
                                remotePHPCard(remote)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showingCustomSheet = true
                } label: {
                    Label("Add Custom Binary", systemImage: "plus")
                }
                .help("Register a custom php / php-fpm binary")

                Button {
                    Task {
                        await appState.refreshInstalledPHPs()
                        await appState.refreshCatalogIfNeeded(force: true)
                    }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh Installed & Available PHP Versions")
            }
        }
        .sheet(item: $editingIniFor) { version in
            PHPIniEditorSheet(version: version)
        }
        .sheet(isPresented: $showingCustomSheet) {
            AddCustomPHPSheet { label, cli, fpm in
                Task { await appState.addCustomPHP(label: label, cliPath: cli, fpmPath: fpm) }
            }
        }
    }

    private func installedPHPRow(_ php: InstalledPHPVersion) -> some View {
        let isActive = appState.activePHP?.id == php.id
        let pendingUpdate = appState.availableUpdate(for: php)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(php.displayName)
                        .font(.headline)
                    if isActive {
                        AerialTag(text: "Active", tint: .green)
                    }
                    AerialTag(text: php.source.rawValue, tint: .secondary)
                    if php.hasFPM { AerialTag(text: "FPM", tint: .blue) }
                    if php.hasCLI { AerialTag(text: "CLI", tint: .purple) }
                }
                Text(php.hasCLI ? php.cliPath : (php.fpmPath ?? php.installDirectory))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if let target = pendingUpdate {
                        Button {
                            Task { await appState.updateManagedPHP(from: php, to: target) }
                        } label: {
                            Label("Update to \(target.version)", systemImage: "arrow.up.circle.fill")
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                        .tint(.blue)
                        .controlSize(.regular)
                        .disabled(appState.installingPHPVersionID != nil)
                    }

                    if !isActive {
                        Button("Set Active") {
                            Task { await appState.selectActivePHP(php.id) }
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)
                    }

                    Button {
                        editingIniFor = php
                    } label: {
                        Label("php.ini", systemImage: "slider.horizontal.3")
                            .padding(.horizontal, 2)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)

                    if php.hasCLI {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(php.cliPath, forType: .string)
                            appState.showToast("Copied PHP CLI path to clipboard")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .controlSize(.regular)
                        .help("Copy PHP CLI path")
                    }

                    if php.source == .managed || php.source == .custom {
                        Button(role: .destructive) {
                            Task { await appState.uninstallPHP(php) }
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .controlSize(.regular)
                        .help(php.source == .managed ? "Uninstall Managed PHP" : "Remove Custom Entry")
                    }
                }
            }
        }
        .padding(16)
        .aerialSurface(cornerRadius: 18, tint: isActive ? .green : nil)
    }

    private func remotePHPCard(_ remote: RemotePHPVersion) -> some View {
        let alreadyInstalled = appState.installedPHPs.contains { $0.source == .managed && $0.version == remote.version }
        let isInstallingThis = appState.installingPHPVersionID == remote.id

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PHP \(remote.version)")
                    .font(.headline)
                Spacer()
                AerialTag(
                    text: remote.channel == "bulk" ? "50+ Exts" : "Common",
                    tint: remote.channel == "bulk" ? .indigo : .secondary
                )
            }

            HStack(spacing: 6) {
                if remote.supportsFPM { AerialTag(text: "FPM", tint: .blue) }
                if remote.supportsCLI { AerialTag(text: "CLI", tint: .purple) }
                Spacer()
                if alreadyInstalled {
                    Label("Installed", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Button {
                        Task { await appState.installRemotePHP(remote) }
                    } label: {
                        if isInstallingThis {
                            ProgressView().controlSize(.mini)
                        } else {
                            Label("Install", systemImage: "arrow.down.circle")
                        }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .disabled(appState.installingPHPVersionID != nil)
                }
            }
        }
        .padding(16)
        .aerialSurface(cornerRadius: 18)
    }
}

// MARK: - php.ini Editor Sheet

private struct PHPIniEditorSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let version: InstalledPHPVersion

    @State private var editorMode = 0
    @State private var settings = PHPIniSettings()
    @State private var rawContent = ""
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("php.ini — \(version.displayName)")
                        .font(.title3.weight(.semibold))
                    Text(appState.layout.phpIniFile(forVersionID: version.id).path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Picker("Mode", selection: $editorMode) {
                    Text("Quick Settings").tag(0)
                    Text("Raw php.ini").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                .onChange(of: editorMode) { _, newValue in
                    if newValue == 1 {
                        rawContent = PHPIniParser.apply(settings, to: rawContent)
                    } else {
                        settings = PHPIniParser.parse(rawContent)
                    }
                }
            }

            if let loadError {
                Text(loadError).foregroundStyle(.red).font(.callout)
            }

            if editorMode == 0 {
                Form {
                    TextField("memory_limit", text: $settings.memoryLimit)
                    TextField("upload_max_filesize", text: $settings.uploadMaxFilesize)
                    TextField("post_max_size", text: $settings.postMaxSize)
                    TextField("max_execution_time (sec)", text: $settings.maxExecutionTime)
                    TextField("error_reporting", text: $settings.errorReporting)
                    TextField("date.timezone", text: $settings.timezone)
                    Toggle("display_errors", isOn: $settings.displayErrors)
                    Toggle("display_startup_errors", isOn: $settings.displayStartupErrors)
                    Toggle("opcache.enable", isOn: $settings.opcacheEnable)
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            } else {
                TextEditor(text: $rawContent)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 340)
                    .aerialWell(cornerRadius: 12)
            }

            HStack {
                Button("Reveal in Finder") {
                    let path = appState.layout.phpIniFile(forVersionID: version.id).path
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
                Button("Save & Reload") {
                    save()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 620, height: 500)
        .presentationBackground(.ultraThinMaterial)
        .onAppear {
            do {
                rawContent = try appState.phpManager.readRawIni(for: version)
                settings = PHPIniParser.parse(rawContent)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private func save() {
        do {
            let finalText = editorMode == 0 ? PHPIniParser.apply(settings, to: rawContent) : rawContent
            try appState.phpManager.writeRawIni(finalText, for: version)
            appState.showToast("Saved php.ini for PHP \(version.version)")
            Task { await appState.restartWebServerIfRunning() }
            dismiss()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

// MARK: - Add Custom PHP Binary Sheet

private struct AddCustomPHPSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (String, String, String?) -> Void

    @State private var label = "Custom PHP"
    @State private var cliPath = ""
    @State private var fpmPath = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Add Custom PHP Binary")
                .font(.title3.weight(.semibold))
            Text("Point AirAMP to any php and/or php-fpm binary anywhere on your Mac (custom build, Herd, MacPorts, Nix, or MAMP).")
                .font(.callout)
                .foregroundStyle(.secondary)

            Form {
                TextField("Label", text: $label)
                HStack {
                    TextField("php CLI Path", text: $cliPath, prompt: Text("/path/to/bin/php"))
                    Button("Browse…") { pickFile { cliPath = $0 } }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                }
                HStack {
                    TextField("php-fpm Path (optional)", text: $fpmPath, prompt: Text("/path/to/sbin/php-fpm"))
                    Button("Browse…") { pickFile { fpmPath = $0 } }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
                Button("Add PHP") {
                    onAdd(label, cliPath, fpmPath.isEmpty ? nil : fpmPath)
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.defaultAction)
                .disabled(cliPath.trimmingCharacters(in: .whitespaces).isEmpty && fpmPath.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 530)
        .presentationBackground(.ultraThinMaterial)
    }

    private func pickFile(completion: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            completion(url.path)
        }
    }
}
