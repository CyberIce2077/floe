import AppKit

// Two things drawn on the Dock: a dot under each icon whose app has a window open (macOS's own dots mark every running
// app, windows or not), and a border with a dark backing.
// ponytail: checks once a second, so dots trail a Dock that moves (auto-hide, magnification); observe the Dock if that bites.
final class DockDots {
    static let shared = DockDots()
    private let queue = DispatchQueue(label: "floe.dockdots", qos: .utility) // a busy app must not stall the main thread
    private var timer: Timer?
    private var checking = false
    private var had: [pid_t: Bool] = [:] // only touched on queue

    private lazy var view = DotsView()
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle] // not over full-screen apps, the Dock is away there
        p.contentView = view
        return p
    }()

    // Behind the Dock, whose glass lets it through.
    private lazy var backing: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) - 1)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.contentView?.wantsLayer = true
        p.contentView?.layer?.backgroundColor = NSColor.black.cgColor
        p.contentView?.layer?.cornerCurve = .continuous
        return p
    }()

    var dots = false { didSet { if dots != oldValue { restart() } } }
    var border = false { didSet { if border != oldValue { restart() } } }
    private var enabled: Bool { dots || border }

    private func restart() {
        timer?.invalidate()
        timer = nil
        guard enabled else { return hide() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        timer?.tolerance = 0.2
        check()
    }

    private func hide() {
        panel.orderOut(nil)
        backing.orderOut(nil)
    }

    private func check() {
        guard !checking else { return }
        checking = true
        let dots = dots
        queue.async { [self] in
            let found = find(icons: dots)
            DispatchQueue.main.async { [self] in
                checking = false
                if enabled { show(found) }
            }
        }
    }

    // The Dock's frame and the icons to mark, in AX coordinates.
    private func find(icons wanted: Bool) -> (dock: CGRect, icons: [CGRect])? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let lists: [AXUIElement] = AXUIElementCreateApplication(dock.processIdentifier).get(kAXChildrenAttribute),
              let list = lists.first(where: { $0.get(kAXRoleAttribute) == kAXListRole }), let frame = list.frame,
              let items: [AXUIElement] = list.get(kAXChildrenAttribute) else { return nil }
        guard wanted else { return (frame, []) }
        let elsewhere = appsWithWindowsElsewhere()
        var has: [pid_t: Bool] = [:]
        let icons = items.compactMap { item -> CGRect? in
            guard item.get("AXIsApplicationRunning") == true, let url: URL = item.get(kAXURLAttribute),
                  let id = Bundle(url: url)?.bundleIdentifier else { return nil }
            let pids = NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)
            for pid in pids { has[pid] = elsewhere.contains(pid) || hasWindowHere(pid) }
            return pids.contains { has[$0] == true } ? item.frame : nil
        }
        had = has
        return (frame, icons)
    }

    // AX lists every open window on the current Spaces, minimized and hidden ones too.
    private func hasWindowHere(_ pid: pid_t) -> Bool {
        // When AX fails, keep the dot as it was.
        guard let windows = AXUIElementCreateApplication(pid).standardWindows else { return had[pid] ?? false }
        return !windows.isEmpty
    }

    // Same rules as the switcher: a real window has a title. Titles need Screen Recording; without it, only the current Spaces count.
    private func appsWithWindowsElsewhere() -> Set<pid_t> {
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        var pids: Set<pid_t> = []
        for w in all {
            guard w[kCGWindowLayer] as? Int == 0, let pid = w[kCGWindowOwnerPID] as? pid_t, !pids.contains(pid),
                  let title = w[kCGWindowName] as? String, !title.isEmpty,
                  let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 80, r.height > 60,
                  let id = w[kCGWindowNumber] as? CGWindowID, hasSpace(id), !hasSpace(id, currentSpaces) else { continue }
            pids.insert(pid)
        }
        return pids
    }

    private func show(_ found: (dock: CGRect, icons: [CGRect])?) {
        guard let (dock, icons) = found, let primary = NSScreen.screens.first?.frame else { return hide() }
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: primary.maxY - r.maxY, width: r.width, height: r.height) }
        let bar = flip(dock)
        // An auto-hidden Dock sits past the screen edge.
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: bar.midX, y: bar.midY)) })?.frame else { return hide() }
        // The Dock reports itself as far above its glass as the glass is from the screen's edge.
        let glass = bar.width >= bar.height ? bar.offsetBy(dx: 0, dy: -(bar.minY - screen.minY) / 2)
            : bar.offsetBy(dx: bar.midX < screen.midX ? -(bar.minX - screen.minX) / 2 : (screen.maxX - bar.maxX) / 2, dy: 0)
        let radius = (min(glass.width, glass.height) * 0.33).rounded() // measured at 35 pt icons
        let area = icons.map(flip).reduce(bar.union(glass)) { $0.union($1) }
        view.frameRect = border ? glass.offsetBy(dx: -area.minX, dy: -area.minY) : nil
        view.radius = radius
        let d: CGFloat = 4
        view.dots = !dots ? [] : icons.map(flip).map { r in
            // Halfway between the icon and the Dock's edge. The Dock doesn't report that gap; 0.15 is measured at 35 pt icons.
            let inset = (min(r.width, r.height) * 0.15 - d / 2).rounded() + d / 2 // whole points keep the dot sharp
            let c = bar.width >= bar.height ? CGPoint(x: r.midX, y: r.minY + inset)
                : CGPoint(x: bar.midX < screen.midX ? r.minX + inset : r.maxX - inset, y: r.midY)
            return CGRect(x: c.x - d / 2 - area.minX, y: c.y - d / 2 - area.minY, width: d, height: d)
        }
        if panel.frame != area { panel.setFrame(area, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        guard border else { return backing.orderOut(nil) }
        if backing.frame != glass { backing.setFrame(glass, display: true) }
        backing.contentView?.layer?.cornerRadius = radius
        if !backing.isVisible { backing.orderFrontRegardless() }
    }
}

private final class DotsView: NSView {
    var dots: [CGRect] = [] { didSet { if dots != oldValue { needsDisplay = true } } }
    var frameRect: CGRect? { didSet { if frameRect != oldValue { needsDisplay = true } } }
    var radius: CGFloat = 0

    override func draw(_: NSRect) {
        if let r = frameRect { outline(NSBezierPath(roundedRect: r.insetBy(dx: border / 2, dy: border / 2), xRadius: radius - border / 2, yRadius: radius - border / 2), Eva.line) }
        Eva.orange.setFill()
        for d in dots { backingAlignedRect(d, options: .alignAllEdgesNearest).fill() }
    }
}
