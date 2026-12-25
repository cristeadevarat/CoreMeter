import AppKit
import Combine
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = TelemetryStore()
    private lazy var dashboard = DashboardWindowController(store: store)
    private lazy var hud = HUDPanelController(
        store: store,
        onOpenDashboard: { [weak self] in
            self?.openDashboard()
        },
        makeContextMenu: { [weak self] in
            self?.makeSharedMenu() ?? NSMenu()
        }
    )
    private lazy var hotkey = HotkeyManager { [weak self] in
        self?.store.isHUDVisible.toggle()
    }

    private var statusItem: NSStatusItem?
    private var cancellables: Set<AnyCancellable> = []
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupSignalHandler()
        setupStatusItem()
        hotkey.register()

        store.$latest
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusButton()
            }
            .store(in: &cancellables)

        store.$menuBarMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        store.$isHUDVisible
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                self?.hud.updateVisibility(visible)
            }
            .store(in: &cancellables)

        store.$theme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.hud.applyAppearance()
                self?.dashboard.applyAppearance()
            }
            .store(in: &cancellables)

        store.$stylePreset
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.hud.applyAppearance()
                self?.dashboard.applyAppearance()
            }
            .store(in: &cancellables)

        hud.updateVisibility(store.isHUDVisible)
        updateStatusItem()

        if UserDefaults.standard.bool(forKey: "openDashboardOnLaunch") {
            dashboard.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkey.unregister()
        termSource?.cancel()
        termSource = nil
        store.shutdown()
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func setupSignalHandler() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            NSApp.terminate(nil)
        }
        source.resume()
        termSource = source
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "com.local.CoreMeter.statusItem"
        item.menu = makeSharedMenu()
        statusItem = item
        updateStatusItem()
    }

    private func makeStatusIcon() -> NSImage? {
        let icon = NSImage(
            systemSymbolName: "gauge.with.dots.needle.67percent",
            accessibilityDescription: "CoreMeter"
        ) ?? NSImage(
            systemSymbolName: "cpu",
            accessibilityDescription: "CoreMeter"
        )
        icon?.isTemplate = true
        return icon
    }

    private func makeSharedMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        rebuildMenu(menu)
        return menu
    }

    private func updateStatusButton() {
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let item = statusItem, let button = item.button else { return }
        switch store.menuBarMode {
        case .off:
            item.isVisible = false

        case .icon:
            let icon = makeStatusIcon()
            button.image = icon
            if icon == nil {
                button.attributedTitle = NSAttributedString(string: "CM")
                button.imagePosition = .noImage
            } else {
                button.attributedTitle = NSAttributedString()
                button.imagePosition = .imageOnly
            }
            item.isVisible = true

        case .ticker:
            let icon = makeStatusIcon()
            button.image = icon
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.attributedTitle = NSAttributedString(
                string: icon != nil ? " \(store.tickerString)" : store.tickerString,
                attributes: [.font: font]
            )
            button.imagePosition = icon != nil ? .imageLeading : .noImage
            item.isVisible = true
        }
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let openItem = NSMenuItem(
            title: "Open Dashboard",
            action: #selector(openDashboard),
            keyEquivalent: "d"
        )
        openItem.target = self
        menu.addItem(openItem)

        let hudItem = NSMenuItem(
            title: store.isHUDVisible ? "Hide Floating HUD (⌃⌥M)" : "Show Floating HUD (⌃⌥M)",
            action: #selector(toggleHUD),
            keyEquivalent: ""
        )
        hudItem.target = self
        hudItem.state = store.isHUDVisible ? .on : .off
        menu.addItem(hudItem)

        let menuBarMenu = NSMenu()
        for mode in MenuBarMode.allCases {
            let item = NSMenuItem(
                title: mode.title,
                action: #selector(selectMenuBarMode(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (store.menuBarMode == mode) ? .on : .off
            menuBarMenu.addItem(item)
        }
        let menuBarRoot = NSMenuItem(title: "Menu Bar", action: nil, keyEquivalent: "")
        menuBarRoot.submenu = menuBarMenu
        menu.addItem(menuBarRoot)

        menu.addItem(.separator())

        let samplingMenu = NSMenu()
        for interval in SamplingInterval.allCases {
            let item = NSMenuItem(
                title: interval.title,
                action: #selector(selectSamplingInterval(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = interval.rawValue
            item.state = (store.samplingInterval == interval) ? .on : .off
            samplingMenu.addItem(item)
        }
        let samplingRoot = NSMenuItem(title: "Sampling", action: nil, keyEquivalent: "")
        samplingRoot.submenu = samplingMenu
        menu.addItem(samplingRoot)

        let styleMenu = NSMenu()
        for preset in StylePreset.allCases {
            let item = NSMenuItem(
                title: preset.title,
                action: #selector(selectStylePreset(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (store.stylePreset == preset) ? .on : .off
            styleMenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let themeMenu = NSMenu()
        for theme in AppTheme.allCases {
            let item = NSMenuItem(
                title: theme.title,
                action: #selector(selectTheme(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = theme.rawValue
            item.state = (store.theme == theme) ? .on : .off
            themeMenu.addItem(item)
        }
        let themeRoot = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        themeRoot.submenu = themeMenu
        menu.addItem(themeRoot)

        let winterItem = NSMenuItem(
            title: "Winter Mode",
            action: #selector(toggleWinterMode),
            keyEquivalent: ""
        )
        winterItem.target = self
        winterItem.state = store.winterMode ? .on : .off
        menu.addItem(winterItem)

        let motionMenu = NSMenu()
        for mode in MotionMode.allCases {
            let item = NSMenuItem(
                title: mode.title,
                action: #selector(selectMotionMode(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (store.motionMode == mode) ? .on : .off
            motionMenu.addItem(item)
        }
        let motionRoot = NSMenuItem(title: "Motion", action: nil, keyEquivalent: "")
        motionRoot.submenu = motionMenu
        menu.addItem(motionRoot)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit CoreMeter",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func openDashboard() {
        dashboard.show()
    }

    @objc private func toggleHUD() {
        store.isHUDVisible.toggle()
    }

    @objc private func selectMenuBarMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = MenuBarMode(rawValue: raw) else { return }
        store.menuBarMode = mode
    }

    @objc private func selectSamplingInterval(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Double,
              let interval = SamplingInterval(rawValue: raw) else { return }
        store.samplingInterval = interval
    }

    @objc private func selectStylePreset(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = StylePreset(rawValue: raw) else { return }
        store.stylePreset = preset
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let theme = AppTheme(rawValue: raw) else { return }
        store.theme = theme
    }

    @objc private func toggleWinterMode() {
        store.winterMode.toggle()
    }

    @objc private func selectMotionMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = MotionMode(rawValue: raw) else { return }
        store.motionMode = mode
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
