import AppKit

// Quit an app when its last window closes.
// AX only sees windows on the current Space, so closing the last window here also quits an app
// that still has windows on another Space.
final class AutoQuit {
    static let shared = AutoQuit()
    private var observers: [pid_t: AXObserver] = [:]
    private var tokens: [NSObjectProtocol] = []

    enum Scope { case off, listed, all }
    var scope = Scope.off {
        didSet {
            guard scope != oldValue else { return }
            stop()
            if scope != .off { start() }
        }
    }

    func covers(_ app: NSRunningApplication) -> Bool {
        switch scope {
        case .off: false
        case .listed: ["com.apple.Preview", "com.apple.iWork.Pages", "com.apple.Passwords"].contains(app.bundleIdentifier)
        case .all: app.bundleIdentifier != "com.apple.finder"
        }
    }

    private func start() {
        NSWorkspace.shared.runningApplications.forEach(watch)
        let nc = NSWorkspace.shared.notificationCenter
        tokens = [
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                // Give the app a moment to bring up its AX interface.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.watch(app) }
            },
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.unwatch(app.processIdentifier)
            },
        ]
    }

    private func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        observers.keys.forEach(unwatch)
    }

    private func watch(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, covers(app),
              pid != getpid(), observers[pid] == nil else { return }
        var obs: AXObserver?
        guard AXObserverCreate(pid, onEvent, &obs) == .success, let obs else { return }
        let el = AXUIElementCreateApplication(pid)
        guard AXObserverAddNotification(obs, el, kAXWindowCreatedNotification as CFString, nil) == .success else { return }
        for w in el.windows { watchClose(obs, w) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observers[pid] = obs
    }

    private func unwatch(_ pid: pid_t) {
        guard let obs = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    }
}

// A closed window can't say what it was, so the context marks Open dialogs up front.
private let openDialog = UnsafeMutableRawPointer(bitPattern: 1)

private func watchClose(_ obs: AXObserver, _ window: AXUIElement) {
    let id: String? = window.get(kAXIdentifierAttribute)
    AXObserverAddNotification(obs, window, kAXUIElementDestroyedNotification as CFString, id == "open-panel" ? openDialog : nil)
}

private func onEvent(_ obs: AXObserver, _ el: AXUIElement, _ note: CFString, _ context: UnsafeMutableRawPointer?) {
    if note as String == kAXWindowCreatedNotification {
        watchClose(obs, el)
        return
    }
    var pid: pid_t = 0
    AXUIElementGetPid(el, &pid)
    // Wait out apps that swap one window for another (welcome screens, tab tear-offs).
    // An Open dialog closes before its document appears, so give the document time to load.
    // ponytail: fixed 5 s; a slower document (big iCloud download) still gets its app quit.
    DispatchQueue.main.asyncAfter(deadline: .now() + (context == openDialog ? 5 : 0.5)) {
        // nil means AX failed (app busy, e.g. behind a system password prompt), not that it has no windows.
        let windows: [AXUIElement]? = AXUIElementCreateApplication(pid).get(kAXWindowsAttribute)
        guard let app = NSRunningApplication(processIdentifier: pid), AutoQuit.shared.covers(app), !app.isTerminated,
              windows?.isEmpty == true else { return }
        app.terminate()
    }
}
