import SwiftUI
import AppKit

struct SitesView: View {
    @EnvironmentObject var appState: AppState
    @State private var showingEditor = false
    @State private var editingSite: VirtualHost?

    var body: some View {
        VStack(spacing: 0) {
            if !appState.missingHostnames.isEmpty {
                hostsWarningBanner
                    .padding(.horizontal, 28)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
            }

            if appState.config.virtualHosts.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(appState.config.virtualHosts) { site in
                            siteCard(site)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editingSite = nil
                    showingEditor = true
                } label: {
                    Label("Add Site", systemImage: "plus")
                }
                .help("Add Virtual Host")
            }
        }
        .sheet(isPresented: $showingEditor) {
            SiteEditorSheet(
                existing: editingSite,
                defaultDocRoot: appState.config.documentRoot,
                installedPHPs: appState.installedPHPs,
                defaultHTTPPort: appState.config.httpPort
            ) { saved in
                Task { await appState.upsertSite(saved) }
            }
        }
    }

    private var hostsWarningBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "network.badge.shield.half.filled")
                .foregroundStyle(.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Custom domain(s) not yet in /etc/hosts")
                    .font(.callout.weight(.semibold))
                Text(appState.missingHostnames.joined(separator: ", "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Sync /etc/hosts") {
                Task { await appState.syncHostsFile() }
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(.orange)
            .controlSize(.small)
        }
        .padding(14)
        .aerialSurface(cornerRadius: 16, tint: .orange)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: "globe")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.secondary)
                Text("No Virtual Hosts Yet")
                    .font(.title3.weight(.semibold))
                Text("Create unlimited local sites with custom domains (e.g. app.test), dedicated ports, local HTTPS, and per-site PHP versions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
                Button {
                    editingSite = nil
                    showingEditor = true
                } label: {
                    Label("Create Your First Site", systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .padding(.top, 4)
            }
            .padding(34)
            .aerialSurface(cornerRadius: 24)
            Spacer()
        }
        .padding(24)
    }

    private func siteCard(_ site: VirtualHost) -> some View {
        let assignedPHP = site.phpVersionID.flatMap { id in
            appState.installedPHPs.first { $0.id == id }
        }

        return HStack(alignment: .center, spacing: 14) {
            Toggle("", isOn: Binding(
                get: { site.isEnabled },
                set: { enabled in
                    var updated = site
                    updated.isEnabled = enabled
                    Task { await appState.upsertSite(updated) }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(site.name)
                        .font(.headline)
                    if site.enableSSL {
                        AerialTag(text: "HTTPS", tint: .green)
                    }
                    if let customPort = site.customPort {
                        AerialTag(text: ":\(customPort.portString)", tint: .blue)
                    }
                }

                if let url = site.effectiveURL(defaultHTTPPort: appState.config.httpPort, defaultHTTPSPort: appState.config.httpsPort) {
                    Button {
                        appState.openInBrowser(url)
                    } label: {
                        Text(url.absoluteString)
                            .font(.callout.monospaced())
                    }
                    .buttonStyle(.link)
                    .disabled(appState.webState != .running || !site.isEnabled)
                }

                Text(site.documentRoot)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            PHPSelectorPill(
                selected: assignedPHP,
                installed: appState.installedPHPs,
                allowGlobalDefault: true,
                globalDefaultLabel: "Global (\(appState.activePHP?.version ?? "Default"))",
                onSelect: { newID in
                    var updated = site
                    updated.phpVersionID = newID
                    Task { await appState.upsertSite(updated) }
                }
            )

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        appState.revealInFinder(site.documentRoot)
                    } label: {
                        Image(systemName: "folder")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Open Document Root in Finder")

                    Button {
                        editingSite = site
                        showingEditor = true
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Edit Site")

                    Button(role: .destructive) {
                        Task { await appState.deleteSite(site) }
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .help("Delete Site")
                }
            }
            .controlSize(.regular)
        }
        .padding(16)
        .aerialSurface(cornerRadius: 18)
        .opacity(site.isEnabled ? 1.0 : 0.62)
    }
}

private struct SiteEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: VirtualHost?
    let installedPHPs: [InstalledPHPVersion]
    let defaultHTTPPort: Int
    let onSave: (VirtualHost) -> Void

    @State private var name: String
    @State private var serverName: String
    @State private var documentRoot: String
    @State private var phpVersionID: String
    @State private var useCustomPort: Bool
    @State private var customPortText: String
    @State private var enableSSL: Bool

    init(
        existing: VirtualHost?,
        defaultDocRoot: String,
        installedPHPs: [InstalledPHPVersion],
        defaultHTTPPort: Int,
        onSave: @escaping (VirtualHost) -> Void
    ) {
        self.existing = existing
        self.installedPHPs = installedPHPs
        self.defaultHTTPPort = defaultHTTPPort
        self.onSave = onSave

        _name = State(initialValue: existing?.name ?? "")
        _serverName = State(initialValue: existing?.serverName ?? "mysite.test")
        _documentRoot = State(initialValue: existing?.documentRoot ?? defaultDocRoot)
        _phpVersionID = State(initialValue: existing?.phpVersionID ?? "__default__")
        _useCustomPort = State(initialValue: existing?.customPort != nil)
        _customPortText = State(initialValue: existing?.customPort.map(String.init) ?? "8081")
        _enableSSL = State(initialValue: existing?.enableSSL ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(existing == nil ? "Add Virtual Host" : "Edit Virtual Host")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Site Name", text: $name, prompt: Text("e.g. Portfolio"))
                TextField("Hostname", text: $serverName, prompt: Text("e.g. portfolio.test or localhost"))

                HStack {
                    TextField("Document Root", text: $documentRoot)
                    Button("Browse…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            documentRoot = url.path
                            _ = try? FileManager.default.contentsOfDirectory(atPath: url.path)
                        }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }

                Picker("PHP Version", selection: $phpVersionID) {
                    Text("Use Global Default PHP").tag("__default__")
                    Divider()
                    ForEach(installedPHPs) { php in
                        Text("PHP \(php.version) (\(php.source.rawValue))").tag(php.id)
                    }
                }

                Toggle("Use Dedicated Port (no /etc/hosts needed for localhost)", isOn: $useCustomPort)
                if useCustomPort {
                    TextField("Port (≥ 1024)", text: $customPortText)
                }

                Toggle("Enable Local HTTPS (Self-Signed SSL)", isOn: $enableSSL)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Create Site" : "Save Changes") {
                    let parsedPort = useCustomPort ? Int(customPortText.trimmingCharacters(in: .whitespaces)) : nil
                    let host = VirtualHost(
                        id: existing?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? serverName : name.trimmingCharacters(in: .whitespacesAndNewlines),
                        serverName: serverName.trimmingCharacters(in: .whitespacesAndNewlines),
                        documentRoot: documentRoot.trimmingCharacters(in: .whitespacesAndNewlines),
                        phpVersionID: phpVersionID == "__default__" ? nil : phpVersionID,
                        customPort: parsedPort,
                        enableSSL: enableSSL,
                        isEnabled: existing?.isEnabled ?? true,
                        notes: existing?.notes ?? ""
                    )
                    onSave(host)
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.defaultAction)
                .disabled(serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || documentRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 530)
        .presentationBackground(.ultraThinMaterial)
    }
}
