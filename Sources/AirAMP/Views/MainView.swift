import SwiftUI

struct MainView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            ZStack(alignment: .bottom) {
                AerialAtmosphereBackdrop(isRunning: appState.webState == .running)

                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 8) {
                    if let error = appState.errorMessage {
                        bannerView(
                            text: error,
                            icon: "exclamationmark.triangle.fill",
                            tint: .red,
                            onDismiss: { appState.errorMessage = nil }
                        )
                    }
                    if let status = appState.statusBanner {
                        bannerView(
                            text: status,
                            icon: "checkmark.circle.fill",
                            tint: .green,
                            onDismiss: { appState.statusBanner = nil }
                        )
                    }
                }
                .padding(.bottom, 18)
                .padding(.horizontal, 24)
                .animation(.snappy(duration: 0.28), value: appState.errorMessage)
                .animation(.snappy(duration: 0.28), value: appState.statusBanner)
            }
            .navigationTitle("")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if appState.webState == .running {
                        Button {
                            appState.openInBrowser(appState.webStartURL)
                        } label: {
                            Label("WebStart", systemImage: "safari")
                        }
                        .help("Open AirAMP WebStart")
                    }

                    if appState.selectedTab != .dashboard {
                        Button {
                            Task { await appState.toggleAllServers() }
                        } label: {
                            Label(
                                appState.isAnyServerRunning ? "Stop" : "Start",
                                systemImage: appState.isAnyServerRunning ? "stop.fill" : "play.fill"
                            )
                        }
                        .tint(appState.isAnyServerRunning ? .red : .green)
                        .disabled(appState.webState == .starting || appState.webState == .stopping)
                        .help(appState.isAnyServerRunning ? "Stop Servers" : "Start Servers")
                    }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 900, minHeight: 610)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                AirAMPLogoView(size: 32, isRunning: appState.webState == .running)
                VStack(alignment: .leading, spacing: 1) {
                    Text("AirAMP")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text(appState.webState == .running ? "Online" : "Local Stack")
                        .font(.caption2)
                        .foregroundStyle(appState.webState == .running ? Color.green : .secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)

            List(AppTab.allCases, selection: $appState.selectedTab) { tab in
                HStack {
                    Label(tab.rawValue, systemImage: tab.icon)
                    Spacer()
                    if tab == .sites && !appState.config.virtualHosts.isEmpty {
                        Text(String(appState.config.virtualHosts.count))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.primary.opacity(0.06), in: Capsule())
                    } else if tab == .php && !appState.installedPHPs.isEmpty {
                        Text(String(appState.installedPHPs.count))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.primary.opacity(0.06), in: Capsule())
                    }
                }
                .tag(tab)
            }
            .listStyle(.sidebar)

            // Quiet, aerial live telemetry pill at the bottom of the sidebar
            HStack(spacing: 9) {
                Circle()
                    .fill(appState.overallState.color)
                    .frame(width: 8, height: 8)
                    .shadow(color: appState.webState == .running ? .green.opacity(0.75) : .clear, radius: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(appState.activePHP.map { "PHP \($0.version)" } ?? "No PHP")
                        .font(.caption.weight(.medium))
                    Text("localhost:\(appState.config.httpPort.portString)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .navigationSplitViewColumnWidth(min: 204, ideal: 218, max: 245)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch appState.selectedTab {
        case .dashboard: DashboardView()
        case .sites: SitesView()
        case .php: PHPVersionsView()
        case .database: DatabaseView()
        case .logs: LogsView()
        case .settings: SettingsView()
        }
    }

    private func bannerView(text: String, icon: String, tint: Color, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(text)
                .font(.callout)
                .lineLimit(3)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .floatingGlass(cornerRadius: 18, tint: tint.opacity(0.16))
        .frame(maxWidth: 620)
    }
}
