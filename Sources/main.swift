// CtrlClickFix - stops macOS from turning Control + left click into a right click.
//
// How it works: a CGEventTap sees every left-click before apps do and removes the
// Control flag from it. The Control KEY itself is untouched, so your game still
// sees "Ctrl held" (sprint) and a normal left click (attack). Real right clicks
// (mouse button or two-finger tap) are never touched.

import Cocoa
import ServiceManagement

// MARK: - Settings

enum Mode: String {
    case everywhere
    case selectedApps
}

final class Settings {
    private let defaults = UserDefaults.standard

    var enabled: Bool {
        get { defaults.object(forKey: "enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "enabled") }
    }

    var mode: Mode {
        get { Mode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .everywhere }
        set { defaults.set(newValue.rawValue, forKey: "mode") }
    }

    /// Apps (bundle id, or name when there is none) where the fix is active in "chosen apps" mode.
    var apps: [String] {
        get { defaults.stringArray(forKey: "apps") ?? [] }
        set { defaults.set(newValue, forKey: "apps") }
    }
}

func appKey(_ app: NSRunningApplication) -> String {
    app.bundleIdentifier ?? app.localizedName ?? "unknown"
}

// MARK: - Click filter

final class ClickFilter {
    private var tap: CFMachPort?
    private(set) var running = false

    /// Decides, per click, whether the Control flag should be removed.
    var shouldStrip: () -> Bool = { true }

    /// Returns false when macOS refuses (Accessibility permission missing).
    @discardableResult
    func start() -> Bool {
        if running { return true }

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
            let filter = Unmanaged<ClickFilter>.fromOpaque(refcon).takeUnretainedValue()
            return filter.handle(type: type, event: event)
        }

        guard let newTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        tap = newTap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        running = true
        return true
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS switches a tap off if it is too slow or after some system events. Turn it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if event.flags.contains(.maskControl) && shouldStrip() {
            event.flags.remove(.maskControl)
        }
        return Unmanaged.passUnretained(event)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private let filter = ClickFilter()
    private var statusItem: NSStatusItem!
    private var frontKey = ""
    private var retryTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let front = NSWorkspace.shared.frontmostApplication {
            frontKey = appKey(front)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        filter.shouldStrip = { [weak self] in
            guard let self = self, self.settings.enabled else { return false }
            switch self.settings.mode {
            case .everywhere:
                return true
            case .selectedApps:
                return self.settings.apps.contains(self.frontKey)
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        startFilter(prompt: true)
        updateIcon()
    }

    // MARK: Permission + start

    private func startFilter(prompt: Bool) {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)

        if trusted && filter.start() {
            retryTimer?.invalidate()
            retryTimer = nil
            return
        }

        // Not allowed yet: check again every 2 seconds so it starts as soon as you tick the box.
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            if AXIsProcessTrusted() && self.filter.start() {
                timer.invalidate()
                self.retryTimer = nil
                self.updateIcon()
            }
        }
    }

    @objc private func appActivated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        frontKey = appKey(app)
    }

    // MARK: Menu bar icon

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        if let image = NSImage(systemSymbolName: "cursorarrow.click", accessibilityDescription: "CtrlClickFix") {
            image.isTemplate = true
            button.image = image
            button.title = ""
        } else {
            button.image = nil
            button.title = "Ctrl"
        }
        button.appearsDisabled = !(filter.running && settings.enabled)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        if !filter.running {
            status = "Needs Accessibility permission"
        } else if !settings.enabled {
            status = "CtrlClickFix is off"
        } else {
            status = "CtrlClickFix is on"
        }
        let header = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if !filter.running {
            menu.addItem(item("Open Accessibility settings...", #selector(openAccessibility)))
        }

        menu.addItem(.separator())
        menu.addItem(item("Enabled", #selector(toggleEnabled), checked: settings.enabled))

        menu.addItem(.separator())
        menu.addItem(item("Fix Ctrl+click everywhere", #selector(setEverywhere), checked: settings.mode == .everywhere))
        menu.addItem(item("Only in chosen apps", #selector(setSelected), checked: settings.mode == .selectedApps))

        if settings.mode == .selectedApps {
            menu.addItem(.separator())
            if settings.apps.isEmpty {
                let none = NSMenuItem(title: "No apps yet", action: nil, keyEquivalent: "")
                none.isEnabled = false
                menu.addItem(none)
            }
            for key in settings.apps {
                menu.addItem(item("Remove \(key)", #selector(removeApp(_:)), object: key))
            }
            if !frontKey.isEmpty && !settings.apps.contains(frontKey) {
                menu.addItem(item("Add current app (\(frontKey))", #selector(addCurrentApp)))
            }
        }

        menu.addItem(.separator())
        menu.addItem(item("Open at login", #selector(toggleLogin), checked: SMAppService.mainApp.status == .enabled))
        menu.addItem(item("Quit CtrlClickFix", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, checked: Bool = false, object: Any? = nil, key: String = "") -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.target = self
        menuItem.state = checked ? .on : .off
        menuItem.representedObject = object
        return menuItem
    }

    // MARK: Actions

    @objc private func toggleEnabled() {
        settings.enabled.toggle()
        updateIcon()
    }

    @objc private func setEverywhere() { settings.mode = .everywhere }
    @objc private func setSelected() { settings.mode = .selectedApps }

    @objc private func addCurrentApp() {
        guard !frontKey.isEmpty, !settings.apps.contains(frontKey) else { return }
        settings.apps.append(frontKey)
    }

    @objc private func removeApp(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        settings.apps.removeAll { $0 == key }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSSound.beep()
        }
    }

    @objc private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - Start

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
