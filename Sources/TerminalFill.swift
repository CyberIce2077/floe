import AppKit

// Closing Terminal's second-to-last tab hides the tab bar. Terminal keeps its row count and shrinks the window instead,
// leaving a gap at the bottom of a window that filled the screen. Fill it again.
final class TerminalFill {
    static let shared = TerminalFill()
    private let bundleID = "com.apple.Terminal"
    private var observer: AXObserver?
    private var token: NSObjectProtocol?

    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            enabled ? start() : stop()
        }
    }

    private func start() {
        watch()
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == bundleID else { return }
            // Give the app a moment to bring up its AX interface.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if self.enabled { self.watch() } }
        }
    }

    private func stop() {
        token.map(NSWorkspace.shared.notificationCenter.removeObserver)
        token = nil
        unwatch()
    }

    private func watch() {
        unwatch() // a relaunched Terminal has a new pid
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        var obs: AXObserver?
        guard AXObserverCreate(app.processIdentifier, onResize, &obs) == .success, let obs,
              AXObserverAddNotification(obs, AXUIElementCreateApplication(app.processIdentifier),
                                        kAXWindowResizedNotification as CFString, nil) == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
    }

    private func unwatch() {
        guard let obs = observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = nil
    }
}

private func onResize(_: AXObserver, _ win: AXUIElement, _: CFString, _: UnsafeMutableRawPointer?) {
    guard NSEvent.pressedMouseButtons == 0 else { return } // being dragged
    // Let Terminal finish taking the tab bar away.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        guard TerminalFill.shared.enabled, NSEvent.pressedMouseButtons == 0,
              win.get("AXFullScreen") != true, let f = win.frame, let target = maximizedFrame(for: f),
              lostTabBar(f, target) else { return }
        win.frame = target
    }
}

// ponytail: goes by size alone, so a window dragged to just this much short of the bottom fills too if Terminal
// reports the resize late; remember each window's last frame if that ever bites.
private func lostTabBar(_ f: CGRect, _ target: CGRect) -> Bool {
    // Under 20 is Terminal snapping to whole rows; a tab bar plus that snapping stays under 80.
    abs(f.minX - target.minX) < 2 && abs(f.minY - target.minY) < 2 && abs(f.width - target.width) < 20
        && (20..<80).contains(target.maxY - f.maxY)
}
