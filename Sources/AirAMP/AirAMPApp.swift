import SwiftUI
import AppKit

final class AirAMPAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            if self.statusBarController == nil {
                self.statusBarController = StatusBarController()
            }
            if let appState = self.appState {
                self.statusBarController?.attach(appState: appState) {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.terminateAllSyncIfConfigured()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running cleanly in the menu bar when the main window is closed
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                window.collectionBehavior.insert(.moveToActiveSpace)
                window.makeKeyAndOrderFront(nil)
                break
            }
        }
        return true
    }
}

@main
struct AirAMPApp: App {
    @NSApplicationDelegateAdaptor(AirAMPAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        Window("AirAMP", id: "main") {
            WindowHostView(appDelegate: appDelegate)
                .environmentObject(appState)
                .containerBackground(.ultraThinMaterial, for: .window)
        }
        .windowStyle(.automatic)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(width: 980, height: 660)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

private struct WindowHostView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.openWindow) private var openWindow
    let appDelegate: AirAMPAppDelegate

    var body: some View {
        MainView()
            .onAppear {
                appDelegate.appState = appState
                if appDelegate.statusBarController == nil {
                    appDelegate.statusBarController = StatusBarController()
                }
                appDelegate.statusBarController?.attach(appState: appState) {
                    openWindow(id: "main")
                }
            }
    }
}
