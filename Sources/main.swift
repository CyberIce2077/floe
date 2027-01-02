import AppKit
import Carbon
import IOKit.pwr_mgt

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ enabled: Bool) -> Int32

let prefs = UserDefaults.standard
prefs.register(defaults: ["switcher": true, "quitOnClose": false, "quitPreview": false, "dockDots": false, "maximize": true, "invertScroll": true, "stayAwake": false, "stayAwakeLocked": false])

final class App: NSObject, NSApplicationDelegate {
    private var tray = Tray()
    private var settings = Settings()
    private var awakeID: IOPMAssertionID = 0
    private var caffeinate: Process?
    private var permissionTimer: Timer?
    private var granted: [Bool] = []
    private var nativeOn: Bool?

    func applicationDidFinishLaunching(_: Notification) {
        // One hung app must never freeze us: cap every AX call.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        Theme.showIcon()
        connect()
        _ = Switcher.shared // start tracking app activation order now
        apply()
        // A focused password field turns on secure input, which hides keys from our tap; the Dock's ⌘Tab still works.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.syncNativeSwitcher() }
        // First run (or a lost grant): explain what's needed instead of a bare system prompt.
        if !Permission.accessibility.granted { settings.show() }
    }

    private func connect() {
        tray.onSettings = { [weak self] in self?.settings.show() }
        tray.onAwake = { [weak self] on in
            prefs.set(on, forKey: "stayAwake")
            self?.apply()
        }
        tray.onAwakeLocked = { [weak self] on in
            prefs.set(on, forKey: "stayAwakeLocked")
            self?.apply()
        }
        settings.onChange = { [weak self] in self?.apply() }
        settings.onRemovePermissions = { [weak self] in self?.removePermissions() }
        settings.onTheme = { [weak self] in self?.themeChanged() }
    }

    // The windows are built for one theme, so they're built again. The switcher and the Dock dots only need drawing again.
    private func themeChanged() {
        Theme.showIcon(switched: true)
        tray.close()
        tray = Tray(tray.item)
        let corner = settings.close()
        settings = Settings()
        connect()
        DockDots.shared.redraw()
        apply()
        settings.show(at: corner)
    }

    func applicationWillTerminate(_: Notification) {
        nativeSwitcher(true)
    }

    func apply() {
        let trusted = AXIsProcessTrusted()
        if trusted { startEventTap() }
        invertScroll = prefs.bool(forKey: "invertScroll")
        maximizeOn = prefs.bool(forKey: "maximize")
        switcherOn = prefs.bool(forKey: "switcher") && eventTapRunning
        syncNativeSwitcher()
        TerminalFill.shared.enabled = maximizeOn && trusted
        DockDots.shared.enabled = prefs.bool(forKey: "dockDots") && trusted
        AutoQuit.shared.scope = !trusted ? .off : prefs.bool(forKey: "quitOnClose") ? .all : prefs.bool(forKey: "quitPreview") ? .listed : .off

        let awake = prefs.bool(forKey: "stayAwake")
        if awake && awakeID == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Floe: Stay Awake" as CFString, &awakeID)
        } else if !awake && awakeID != 0 {
            IOPMAssertionRelease(awakeID)
            awakeID = 0
        }
        let awakeLocked = prefs.bool(forKey: "stayAwakeLocked")
        keepAwakeLocked(awakeLocked)

        let missing = Permission.allCases.filter { !$0.granted }
        granted = Permission.allCases.map(\.granted)
        tray.update(awake: awake, awakeLocked: awakeLocked, missing: missing)
        settings.refresh()
        watchPermissions(missing.isEmpty == false || (trusted && !eventTapRunning))
    }

    // Stay awake's assertion stops counting once the screen is off, as after locking; caffeinate blocks the Mac's own sleep.
    private func keepAwakeLocked(_ on: Bool) {
        guard on else {
            caffeinate?.terminate()
            caffeinate = nil
            return
        }
        guard caffeinate?.isRunning != true else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        p.arguments = ["-i", "-s", "-w", "\(getpid())"] // -w: it ends with Floe, even after a crash
        // Someone's `killall caffeinate` must not leave the switch on with nothing behind it: start it again.
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.apply() } }
        do { try p.run(); caffeinate = p } catch { NSLog("Floe: caffeinate didn't start: \(error)") }
    }

    // While something is missing, pick up grants from System Settings within a second.
    private func watchPermissions(_ on: Bool) {
        guard on else {
            permissionTimer?.invalidate()
            permissionTimer = nil
            return
        }
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            // The event tap can lag the Accessibility grant by a moment, so retry until it runs.
            if Permission.allCases.map(\.granted) != granted || (AXIsProcessTrusted() && !eventTapRunning) { apply() }
        }
    }

    // Revoke every privacy grant for Floe, then quit; the next launch starts from a clean slate.
    private func removePermissions() {
        nativeSwitcher(true) // without Accessibility the tap goes deaf, so hand ⌘Tab back first
        Permission.reset("All")
        NSApp.terminate(nil)
    }

    private func syncNativeSwitcher() {
        let on = !switcherOn || IsSecureEventInputEnabled()
        guard on != nativeOn else { return }
        nativeOn = on
        nativeSwitcher(on)
    }

    // ⌘Tab / ⌘⇧Tab belong to the Dock unless we switch its hotkeys off.
    private func nativeSwitcher(_ on: Bool) {
        _ = CGSSetSymbolicHotKeyEnabled(1, on)
        _ = CGSSetSymbolicHotKeyEnabled(2, on)
    }
}

// pkill / logout send SIGTERM; route it through terminate so the native ⌘Tab comes back.
signal(SIGTERM, SIG_IGN)
let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
sigterm.setEventHandler { NSApp.terminate(nil) }
sigterm.resume()

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
