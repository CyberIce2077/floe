import AppKit
import ServiceManagement

// The lock on a feature that needs Accessibility; a click asks for it.
private final class Lock: NSImageView {
    override func resetCursorRects() { if eva { addCursorRect(bounds, cursor: .pointingHand) } }
}

private final class RemoveButton: NSButton {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

// Starts at the top, not the bottom.
private final class TopClip: NSClipView {
    override var isFlipped: Bool { true }
}

final class Settings: NSObject {
    var onChange: () -> Void = {}
    var onRemovePermissions: () -> Void = {}
    var onTheme: () -> Void = {}

    private var window: NSWindow?
    private let scroll = NSScrollView()
    private lazy var height = scroll.heightAnchor.constraint(equalToConstant: 0)
    private var switches: [String: OnOff] = [:]
    private var permissionViews: [Permission: (allowed: NSView, allow: NSView)] = [:]
    private var removeButton: NSView?
    // Features that need Accessibility: their switch, lock and detail line.
    private var gated: [(sw: OnOff, lock: NSView, note: NSTextField, detail: String)] = []

    // `corner` is where the window's top left goes: a theme change builds it again in the same place.
    func show(at corner: NSPoint? = nil) {
        if window == nil { window = makeWindow() }
        refresh()
        fit((window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800)
        if let corner, let window {
            window.layoutIfNeeded()
            window.setFrameTopLeftPoint(corner)
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless() // activation can be refused; never open behind other windows
    }

    // Closes the window, and says where its top left was.
    func close() -> NSPoint? {
        guard let window, window.isVisible else { return nil }
        window.orderOut(nil)
        return NSPoint(x: window.frame.minX, y: window.frame.maxY)
    }

    func refresh() {
        guard window != nil else { return }
        for (key, sw) in switches { sw.state = prefs.bool(forKey: key) ? .on : .off }
        for (p, v) in permissionViews {
            v.allowed.isHidden = !p.granted
            v.allow.isHidden = p.granted
        }
        removeButton?.isHidden = !Permission.allCases.contains(where: \.granted)
        // Locked features keep showing the saved choice, so they come back as they were once allowed.
        let locked = !Permission.accessibility.granted
        for g in gated {
            g.sw.isEnabled = !locked
            g.lock.isHidden = !locked
            g.note.stringValue = locked ? "Needs Accessibility" : g.detail
            g.note.textColor = locked ? Ink.warm : Ink.dim
        }
    }

    // As tall as its content, or scrolling where the screen is shorter than that.
    private func fit(_ space: CGFloat) {
        height.constant = min(scroll.documentView?.fittingSize.height ?? 0, space)
    }

    private func makeWindow() -> NSWindow {
        func toggle(_ key: String) -> OnOff {
            let sw = onOff(self, #selector(toggled))
            sw.identifier = NSUserInterfaceItemIdentifier(key)
            switches[key] = sw
            return sw
        }
        func gate(_ icon: String, _ title: String, _ detail: String, _ key: String, tint: NSColor) -> NSView {
            let text = note(detail)
            let lock = symbol("lock.fill", size: 12, color: eva ? Eva.orange : Ink.dim, in: Lock())
            if eva { lock.showsHand() }
            lock.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(requestAccessibility)))
            NSLayoutConstraint.activate([lock.widthAnchor.constraint(equalToConstant: 14), lock.heightAnchor.constraint(equalToConstant: 16)])
            lock.toolTip = "Allow Accessibility to use \(title.lowercased())"
            let sw = toggle(key)
            gated.append((sw, lock, text, detail))
            let accessory = NSStackView()
            accessory.spacing = 6
            accessory.setViews([lock, sw], in: .trailing)
            accessory.widthAnchor.constraint(equalToConstant: 66).isActive = true // the switch stays put when the lock hides
            return featureRow(icon, title, text, accessory, tint: tint)
        }
        func permission(_ p: Permission) -> NSView {
            let allowed = allowedMark()
            let allow = Chip("", "Allow", primary: true, height: 24, target: self, action: #selector(requestPermission))
            allow.identifier = NSUserInterfaceItemIdentifier(p.rawValue)
            permissionViews[p] = (allowed, allow)
            let status = NSStackView()
            status.setViews([allowed, allow], in: .trailing)
            status.widthAnchor.constraint(equalToConstant: eva ? 96 : 84).isActive = true // same column whatever the state
            return status
        }
        func group(_ kanji: String, _ title: String, _ rows: [NSView], footer: NSView? = nil) -> [NSView] {
            let body = stack(Array(rows.map { [$0, divider()] }.joined().dropLast()), spacing: 9)
            stretch(body)
            return [sectionTitle(kanji, title), Panel(body, inset: 10)] + (footer.map { [$0] } ?? [])
        }

        let login = onOff(self, #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let theme = picker(Theme.allCases.map(\.name), selected: Theme.allCases.firstIndex(of: .current)!, width: 110, target: self, action: #selector(pickTheme))

        let remove = RemoveButton(title: "Remove All Permissions…", target: self, action: #selector(removePermissions))
        remove.isBordered = false
        remove.showsHand() // in both themes
        remove.attributedTitle = text(remove.title, eva ? 11 : 12, eva ? .medium : .regular, Ink.hot)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = stack([spacer, remove], vertical: false)
        footer.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 4, right: 4)
        removeButton = remove

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let header = stack([icon, stack([name("Floe", size: 17, weight: eva ? .heavy : .semibold),
                                         label("Version \(version)", size: 11, color: Ink.dim)], spacing: 1)],
                           vertical: false, spacing: 12)

        let root = stack(
            [header] + group("権限", "Permissions", [
                featureRow("hand.raised.fill", "Accessibility", note("Required for ⌘Tab, scrolling and windows"), permission(.accessibility), tint: .systemBlue),
                featureRow("rectangle.inset.filled.on.rectangle", "Screen Recording", note("Optional · live window previews in ⌘Tab"), permission(.screenRecording), tint: .systemPurple),
            ], footer: footer) + group("窓", "Windows", [
                gate("rectangle.stack.fill", "Window switcher", "⌘Tab with previews and window counts", "switcher", tint: .systemIndigo),
                gate("xmark", "Quit on close", "Quit apps when their last window closes", "quitOnClose", tint: .systemRed),
                gate("doc", "Quit some apps on close", "Only Preview, Pages and Passwords", "quitPreview", tint: .systemRed),
                gate("dock.rectangle", "Dock dots", "Mark apps that have a window open", "dockDots", tint: .systemTeal),
                gate("arrow.up.left.and.arrow.down.right", "Maximize windows", "Green button fills the screen · ⌥ for full screen", "maximize", tint: .systemGreen),
            ]) + group("入力", "Mouse", [
                gate("computermouse.fill", "Invert mouse scrolling", "Wheel mice only, trackpad stays natural", "invertScroll", tint: .systemOrange),
            ]) + group("外観", "Appearance", [
                featureRow("paintpalette.fill", "Theme", note("How Floe looks"), theme, tint: .systemPink),
            ]) + group("本体", "System", [
                featureRow("cup.and.heat.waves.fill", "Stay awake", note("Keep the display and Mac from sleeping"), toggle("stayAwake"), tint: .systemBrown),
                featureRow("lock.fill", "Stay awake when locked", note("Keep the Mac running with the screen off"), toggle("stayAwakeLocked"), tint: .systemBrown),
                featureRow("power", "Launch at login", note("Start Floe when you log in"), login, tint: .systemGray),
            ]),
            spacing: 8)
        root.setCustomSpacing(14, after: header)
        root.edgeInsets = NSEdgeInsets(top: 40, left: 16, bottom: 16, right: 16) // clears the traffic lights
        for v in root.arrangedSubviews { v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true }
        root.widthAnchor.constraint(equalToConstant: eva ? 500 : 420).isActive = true

        let content = NSView()
        scroll.contentView = TopClip()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        root.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = root
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            root.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor),
            height,
        ])
        fit(NSScreen.main?.visibleFrame.height ?? 800)
        pin(scroll, in: content)

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        w.title = "Floe Settings"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        dress(w, content)
        w.contentView = content
        w.center()
        return w
    }

    @objc private func toggled(_ sender: NSControl) {
        guard let sw = sender as? OnOff else { return }
        prefs.set(sw.state == .on, forKey: sw.identifier!.rawValue)
        onChange()
    }

    @objc private func pickTheme(_ p: NSPopUpButton) {
        let t = Theme.allCases[p.indexOfSelectedItem]
        guard t != .current else { return }
        Theme.current = t
        DispatchQueue.main.async { self.onTheme() } // once the menu is done with this window
    }

    @objc private func requestAccessibility() { Permission.accessibility.request() }

    @objc private func requestPermission(_ sender: NSButton) {
        Permission(rawValue: sender.identifier!.rawValue)?.request()
    }

    @objc private func removePermissions() {
        let alert = NSAlert()
        alert.messageText = "Remove all permissions?"
        alert.informativeText = "Floe gives up Accessibility and Screen Recording access and quits. Open it again whenever you want to allow them."
        alert.addButton(withTitle: "Remove and Quit").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window!) { [weak self] r in
            if r == .alertFirstButtonReturn { self?.onRemovePermissions() }
        }
    }

    @objc private func toggleLogin(_ sender: NSControl) {
        guard let sw = sender as? OnOff else { return }
        do {
            try sw.state == .on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            sw.state = sw.state == .on ? .off : .on
            NSAlert(error: error).runModal()
        }
    }
}
