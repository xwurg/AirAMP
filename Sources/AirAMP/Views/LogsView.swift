import SwiftUI
import AppKit
import Combine

struct LogsView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedSource: LogSource = .app
    @State private var searchText = ""
    @State private var logContent = ""
    @State private var autoRefresh = true
    @Namespace private var tabNamespace

    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private var displayedText: String {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return logContent }
        return logContent
            .components(separatedBy: .newlines)
            .filter { $0.lowercased().contains(q) }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(spacing: 14) {
            // Horizontally scrollable capsule Liquid Glass log tabs — never overflows the window!
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(LogSource.allCases) { source in
                            let isSelected = selectedSource == source
                            Button {
                                withAnimation(.snappy(duration: 0.22)) {
                                    selectedSource = source
                                }
                            } label: {
                                Label(source.rawValue, systemImage: source.icon)
                                    .font(.callout.weight(isSelected ? .semibold : .regular))
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 4)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .tint(isSelected ? .accentColor : nil)
                            .glassEffectID(source.id, in: tabNamespace)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Airy monospace log viewer with safe clipping & smooth scrolling
            ScrollView([.vertical, .horizontal]) {
                Group {
                    if displayedText.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: selectedSource.icon)
                                .font(.title2)
                                .foregroundStyle(.tertiary)
                            Text(logContent.isEmpty ? "\(selectedSource.rawValue) log is empty." : "No log lines match \"\(searchText)\".")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 260)
                        .padding(24)
                    } else {
                        Text(displayedText)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .aerialSurface(cornerRadius: 18)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(text: $searchText, placement: .toolbar, prompt: "Filter logs…")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle("Live", isOn: $autoRefresh)
                    .toggleStyle(.button)
                    .help("Auto-refresh log every 1.5s")

                Button {
                    reloadLog()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Reload Log")

                Button {
                    let url = appState.layout.logFile(for: selectedSource)
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                .help("Reveal Log File in Finder")

                Button(role: .destructive) {
                    LogReader.clear(url: appState.layout.logFile(for: selectedSource))
                    reloadLog()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .help("Clear Log")
            }
        }
        .onAppear { reloadLog() }
        .onChange(of: selectedSource) { _, _ in reloadLog() }
        .onReceive(timer) { _ in
            if autoRefresh { reloadLog() }
        }
    }

    private func reloadLog() {
        let url = appState.layout.logFile(for: selectedSource)
        logContent = LogReader.readTail(of: url)
    }
}
