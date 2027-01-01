import AppKit

// A dark backing behind the menu bar and a border along its bottom edge, on every display that shows one.
final class MenuBarBorder {
    static let shared = MenuBarBorder()
    private var panels: [NSPanel] = []
    private var observer: Any?

    var enabled = false { didSet { if enabled != oldValue { update() } } }
    // macOS picks the menu bar's text color from the wallpaper. Dark text on a dark backing would vanish, so then only the line shows.
    var dark = true { didSet { if dark != oldValue { update() } } }

    private init() {
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.update()
        }
    }

    private func update() {
        panels.forEach { $0.orderOut(nil) }
        panels = !enabled ? [] : NSScreen.screens.compactMap { screen in
            let height = screen.frame.maxY - screen.visibleFrame.maxY
            guard height > 0 else { return nil } // hidden until the pointer gets there
            return panel(NSRect(x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height))
        }
        panels.forEach { $0.orderFrontRegardless() }
    }

    // AppKit moves a window out from under the menu bar, which is where this one belongs.
    private final class Strip: NSPanel {
        override func constrainFrameRect(_ r: NSRect, to _: NSScreen?) -> NSRect { r }
    }

    private func panel(_ r: NSRect) -> NSPanel {
        let p = Strip(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isReleasedWhenClosed = false
        p.level = NSWindow.Level(Int(CGWindowLevelForKey(.mainMenuWindow)) - 1) // behind the bar, which is see-through
        p.isOpaque = false
        p.backgroundColor = dark ? Eva.backing : .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.colorSpace = .sRGB
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle] // not over full-screen apps, the bar is away there
        let line = NSBox(frame: NSRect(x: 0, y: 0, width: r.width, height: border))
        line.boxType = .custom
        line.borderWidth = 0
        line.fillColor = Eva.line
        p.contentView?.addSubview(line)
        p.setFrame(r, display: false)
        return p
    }
}
