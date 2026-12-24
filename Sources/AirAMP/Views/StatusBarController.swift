import AppKit
import Combine
import SwiftUI

/// Native AppKit NSStatusItem + NSMenu menu bar controller.
/// Unlike SwiftUI's MenuBarExtra, NSStatusItem renders its NSMenu reliably across
/// every macOS Desktop Space and fullscreen Space without stealing focus back to Desktop 1.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu: NSMenu
    private weak var appState: AppState?
    private var openMainWindowAction: (() -> Void)?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.menu = NSMenu()
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        updateIcon(isRunning: false)
    }

    func attach(appState: AppState, openMainWindow: @escaping () -> Void) {
        self.appState = appState
        self.openMainWindowAction = openMainWindow

        cancellables.removeAll()
        appState.$webState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.updateIcon(isRunning: state == .running)
            }
            .store(in: &cancellables)

        updateIcon(isRunning: appState.webState == .running)
    }

    private func updateIcon(isRunning: Bool) {
        guard let button = statusItem.button else { return }
        let symbolName = isRunning ? "bolt.horizontal.circle.fill" : "server.rack"
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "AirAMP") {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            let configured = image.withSymbolConfiguration(config) ?? image
            configured.isTemplate = true
            button.image = configured
        }
        button.toolTip = isRunning ? "AirAMP — Running" : "AirAMP — Stopped"
    }

    // MARK: - NSMenuDelegate

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            rebuildMenu()
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        guard let appState else { return }

        // Status header
        let running = appState.webState == .running
        let statusTitle: String
        if let php = appState.activePHP {
            statusTitle = "\(running ? "● Running" : "○ Stopped")  ·  PHP \(php.version)"
        } else {
            statusTitle = running ? "● AirAMP Running" : "○ AirAMP Stopped"
        }
        let headerItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(.separator())

        // Start / Stop Servers
        let isBusy = appState.webState == .starting || appState.webState == .stopping
        let toggleTitle = appState.isAnyServerRunning ? "Stop Servers" : "Start Servers"
        let toggleItem = makeItem(
            title: toggleTitle,
            symbol: appState.isAnyServerRunning ? "stop.fill" : "play.fill",
            action: #selector(handleToggleServers),
            enabled: !isBusy
        )
        menu.addItem(toggleItem)

        // Switch PHP Version submenu
        if !appState.installedPHPs.isEmpty {
            let phpParent = makeItem(
                title: "Switch PHP Version",
                symbol: "chevron.left.forwardslash.chevron.right",
                action: nil,
                enabled: true
            )
            let phpSubmenu = NSMenu()
            for php in appState.installedPHPs {
                let item = NSMenuItem(
                    title: "PHP \(php.version) (\(php.source.rawValue))",
                    action: #selector(handleSelectPHP(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = php.id
                item.state = (appState.activePHP?.id == php.id) ? .on : .off
                phpSubmenu.addItem(item)
            }
            phpParent.submenu = phpSubmenu
            menu.addItem(phpParent)
        }

        menu.addItem(.separator())

        // Quick browser links
        menu.addItem(makeItem(
            title: "Open WebStart",
            symbol: "safari",
            action: #selector(handleOpenWebStart),
            enabled: running
        ))

        menu.addItem(makeItem(
            title: "Open localhost:\(appState.config.httpPort.portString)",
            symbol: "globe",
            action: #selector(handleOpenDefaultSite),
            enabled: running
        ))

        menu.addItem(makeItem(
            title: "Open phpMyAdmin",
            symbol: "tablecells",
            action: #selector(handleOpenPhpMyAdmin),
            enabled: running
        ))

        // Enabled virtual hosts submenu
        let enabledSites = appState.config.virtualHosts.filter(\.isEnabled)
        if !enabledSites.isEmpty {
            let sitesParent = makeItem(
                title: "Open Site",
                symbol: "link",
                action: nil,
                enabled: running
            )
            let sitesSubmenu = NSMenu()
            for site in enabledSites {
                let url = site.effectiveURL(
                    defaultHTTPPort: appState.config.httpPort,
                    defaultHTTPSPort: appState.config.httpsPort
                )
                let item = NSMenuItem(
                    title: site.name,
                    action: #selector(handleOpenSite(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = url
                item.isEnabled = running && url != nil
                sitesSubmenu.addItem(item)
            }
            sitesParent.submenu = sitesSubmenu
            menu.addItem(sitesParent)
        }

        menu.addItem(.separator())

        menu.addItem(makeItem(
            title: "Show AirAMP Window",
            symbol: "macwindow",
            action: #selector(handleShowMainWindow),
            enabled: true
        ))

        menu.addItem(makeItem(
            title: "Open htdocs in Finder",
            symbol: "folder",
            action: #selector(handleOpenHtdocs),
            enabled: true
        ))

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit AirAMP", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func makeItem(title: String, symbol: String, action: Selector?, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            item.image = image.withSymbolConfiguration(config) ?? image
        }
        return item
    }

    // MARK: - Actions

    @objc private func handleToggleServers() {
        guard let appState else { return }
        Task { await appState.toggleAllServers() }
    }

    @objc private func handleSelectPHP(_ sender: NSMenuItem) {
        guard let appState, let versionID = sender.representedObject as? String else { return }
        Task { await appState.selectActivePHP(versionID) }
    }

    @objc private func handleOpenWebStart() {
        guard let appState else { return }
        appState.openInBrowser(appState.webStartURL)
    }

    @objc private func handleOpenDefaultSite() {
        guard let appState else { return }
        appState.openInBrowser(appState.defaultSiteURL)
    }

    @objc private func handleOpenPhpMyAdmin() {
        guard let appState else { return }
        appState.openInBrowser(appState.phpMyAdminURL)
    }

    @objc private func handleOpenSite(_ sender: NSMenuItem) {
        guard let appState, let url = sender.representedObject as? URL else { return }
        appState.openInBrowser(url)
    }

    @objc private func handleShowMainWindow() {
        // Bring existing main window directly onto the current Space if open, or re-open via SwiftUI
        let existingWindow = NSApp.windows.first { win in
            win.canBecomeMain && win.className.contains("AppKitWindow") || win.title == "AirAMP"
        }
        if let existingWindow {
            existingWindow.collectionBehavior.insert(.moveToActiveSpace)
            NSApp.activate(ignoringOtherApps: true)
            existingWindow.makeKeyAndOrderFront(nil)
        } else {
            openMainWindowAction?()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func handleOpenHtdocs() {
        guard let appState else { return }
        appState.revealInFinder(appState.config.documentRoot)
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }
}
