import AppKit
import ServiceManagement

// The lock on a feature that needs Accessibility; a click asks for it.
private final class Lock: NSImageView {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

private final class RemoveButton: NSButton {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

final class Settings: NSObject {
    var onChange: () -> Void = {}
    var onRemovePermissions: () -> Void = {}

    private var window: NSWindow?
    private var switches: [String: Switch] = [:]
    private var permissionViews: [Permission: (allowed: NSView, allow: NSView)] = [:]
    private var removeButton: NSView?
    // Features that need Accessibility: their switch, lock and detail line.
    private var gated: [(sw: Switch, lock: NSView, note: NSTextField, detail: String)] = []

    func show() {
        if window == nil { window = makeWindow() }
        refresh()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless() // activation can be refused; never open behind other windows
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
            g.note.textColor = locked ? Eva.orange : Eva.dim
        }
    }

    private func makeWindow() -> NSWindow {
        func toggle(_ key: String) -> Switch {
            let sw = Switch(target: self, action: #selector(toggled))
            sw.identifier = NSUserInterfaceItemIdentifier(key)
            switches[key] = sw
            return sw
        }
        func gate(_ icon: String, _ title: String, _ detail: String, _ key: String) -> NSView {
            let text = note(detail)
            let lock = symbol("lock.fill", size: 12, color: Eva.orange, in: Lock())
            lock.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(requestAccessibility)))
            NSLayoutConstraint.activate([lock.widthAnchor.constraint(equalToConstant: 14), lock.heightAnchor.constraint(equalToConstant: 16)])
            lock.toolTip = "Allow Accessibility to use \(title.lowercased())"
            let sw = toggle(key)
            gated.append((sw, lock, text, detail))
            let accessory = NSStackView()
            accessory.spacing = 6
            accessory.setViews([lock, sw], in: .trailing)
            accessory.widthAnchor.constraint(equalToConstant: 66).isActive = true // the switch stays put when the lock hides
            return featureRow(icon, title, text, accessory)
        }
        func permission(_ p: Permission) -> NSView {
            let allowed = Badge("許可", "Allowed", Eva.green)
            let allow = Chip("", "Allow", primary: true, height: 24, target: self, action: #selector(requestPermission))
            allow.identifier = NSUserInterfaceItemIdentifier(p.rawValue)
            permissionViews[p] = (allowed, allow)
            let status = NSStackView()
            status.setViews([allowed, allow], in: .trailing)
            status.widthAnchor.constraint(equalToConstant: 96).isActive = true // same column whatever the state
            return status
        }
        func group(_ kanji: String, _ title: String, _ rows: [NSView], footer: NSView? = nil) -> [NSView] {
            let body = stack(Array(rows.map { [$0, divider()] }.joined().dropLast()), spacing: 9)
            stretch(body)
            return [sectionTitle(kanji, title), Panel(body, inset: 10)] + (footer.map { [$0] } ?? [])
        }

        let login = Switch(target: self, action: #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let remove = RemoveButton(title: "Remove All Permissions…", target: self, action: #selector(removePermissions))
        remove.isBordered = false
        remove.attributedTitle = text(remove.title, 11, .medium, Eva.red)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = stack([spacer, remove], vertical: false)
        footer.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 4, right: 4)
        removeButton = remove

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let header = stack([icon, stack([name("Floe", size: 17, weight: .heavy),
                                         label("Version \(version)", size: 11, color: Eva.dim)], spacing: 1)],
                           vertical: false, spacing: 12)

        let root = stack(
            [header] + group("権限", "Permissions", [
                featureRow("hand.raised.fill", "Accessibility", note("Required for ⌘Tab, scrolling and windows"), permission(.accessibility)),
                featureRow("rectangle.inset.filled.on.rectangle", "Screen Recording", note("Optional · live window previews in ⌘Tab"), permission(.screenRecording)),
            ], footer: footer) + group("窓", "Windows", [
                gate("rectangle.stack.fill", "Window switcher", "⌘Tab with previews and window counts", "switcher"),
                gate("xmark", "Quit on close", "Quit apps when their last window closes", "quitOnClose"),
                gate("doc", "Quit some apps on close", "Only Preview, Pages and Passwords", "quitPreview"),
                gate("dock.rectangle", "Dock dots", "Mark apps that have a window open", "dockDots"),
                gate("menubar.dock.rectangle", "Dock border", "Frame the Dock and darken it", "dockBorder"),
                featureRow("menubar.rectangle", "Menu bar border", note("Darken it, with a line along the bottom"), toggle("menuBarBorder")),
                gate("arrow.up.left.and.arrow.down.right", "Maximize windows", "Green button fills the screen · ⌥ for full screen", "maximize"),
            ]) + group("入力", "Mouse", [
                gate("computermouse.fill", "Invert mouse scrolling", "Wheel mice only, trackpad stays natural", "invertScroll"),
            ]) + group("本体", "System", [
                featureRow("cup.and.heat.waves.fill", "Stay awake", note("Keep the display and Mac from sleeping"), toggle("stayAwake")),
                featureRow("lock.fill", "Stay awake when locked", note("Keep the Mac running with the screen off"), toggle("stayAwakeLocked")),
                featureRow("power", "Launch at login", note("Start Floe when you log in"), login),
            ]),
            spacing: 8)
        root.setCustomSpacing(14, after: header)
        root.edgeInsets = NSEdgeInsets(top: 40, left: 16, bottom: 16, right: 16) // clears the traffic lights
        for v in root.arrangedSubviews { v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true }
        root.widthAnchor.constraint(equalToConstant: 500).isActive = true

        let content = NSView()
        pin(root, in: content)
        pin(Scanlines(), in: content)

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        w.title = "Floe Settings"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = .black
        w.colorSpace = .sRGB // as in the switcher
        w.contentView = content
        w.center()
        return w
    }

    @objc private func toggled(_ sw: Switch) {
        prefs.set(sw.state == .on, forKey: sw.identifier!.rawValue)
        onChange()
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

    @objc private func toggleLogin(_ sw: Switch) {
        do {
            try sw.state == .on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            sw.state = sw.state == .on ? .off : .on
            NSAlert(error: error).runModal()
        }
    }
}
