import AppKit

// The menu bar icon, a template: the app icon's floe. In Eva it's over a slanted waterline in the panels' frame, like Cryo's,
// on whole points so it's sharp on a 1x display, and the glint takes the frame's top right corner while it's on.
private func menuBarIcon(glint: Bool) -> NSImage {
    let img = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { [eva] _ in
        func fill(_ pts: [(CGFloat, CGFloat)], _ alpha: CGFloat = 1) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: pts[0].0, y: pts[0].1))
            for q in pts.dropFirst() { path.line(to: NSPoint(x: q.0, y: q.1)) }
            path.close()
            NSColor.black.withAlphaComponent(alpha).setFill()
            path.fill()
        }
        guard eva else {
            fill([(4.6, 9.6), (6.6, 13.2), (9.2, 16.8), (12.2, 17.6), (14.8, 14), (16, 9.6)])
            // A thin gap is the water surface; the faint body below is the part you don't see.
            fill([(3, 8.4), (17.6, 8.4), (19, 5.2), (16.4, 1.6), (10.6, 0.4), (4.6, 1.2), (1.8, 4.8)], 0.4)
            NSColor.black.setFill()
            NSRect(x: 0, y: 8.6, width: 2.4, height: 0.8).fill()
            NSRect(x: 18.2, y: 8.6, width: 2.4, height: 0.8).fill()
            return true
        }
        outline(cut(NSRect(x: 1, y: 1, width: 20, height: 16), 5), .black)
        fill([(6, 9), (9, 14), (12, 14), (16, 9)])
        for x in [5, 9, 13] as [CGFloat] { fill([(x, 5), (x + 2, 5), (x + 3, 7), (x + 1, 7)], 0.6) }
        if glint { NSRect(x: 15, y: 11, width: 7, height: 7).fill(using: .clear) }
        return true
    }
    img.isTemplate = true
    img.accessibilityDescription = "Floe"
    return img
}

// Stay awake's glint, the icon's four-point star, icy blue or Eva's orange. It sits on top of the template icon, which keeps
// macOS's own tinting, and twinkles in once when switched on; Core Animation runs that, so nothing ticks afterwards.
private final class Glint: NSView {
    private let star = CAShapeLayer()
    private(set) var isOn = false

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        wantsLayer = true
        let path = CGMutablePath(), r: CGFloat = 3.4
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4, d = i % 2 == 0 ? r : r * 0.28
            let pt = CGPoint(x: 4 + d * sin(a), y: 4 + d * cos(a))
            i == 0 ? path.move(to: pt) : path.addLine(to: pt)
        }
        path.closeSubpath()
        star.path = path
        star.bounds = bounds
        star.position = CGPoint(x: 4, y: 4)
        star.opacity = 0
        layer?.addSublayer(star)
    }

    required init?(coder: NSCoder) { fatalError() }

    // Darker on a light menu bar, brighter on a dark one, so it reads on either.
    override func viewDidChangeEffectiveAppearance() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        star.fillColor = (eva ? dark ? Eva.orange : color("b85a00") : color(dark ? "7dc7f5" : "2e8fd9")).cgColor
        CATransaction.commit()
    }

    func set(_ on: Bool, animated: Bool) {
        guard on != isOn else { return }
        isOn = on
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        star.opacity = on ? 1 : 0
        CATransaction.commit()
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let anim = CAAnimationGroup()
        if on {
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [0, 1.5, 0.9, 1]
            scale.keyTimes = [0, 0.45, 0.75, 1]
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = -CGFloat.pi / 2
            spin.toValue = 0
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.2
            anim.animations = [scale, spin, fade]
            anim.duration = 0.55
            anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        } else {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1
            scale.toValue = 0.3
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            anim.animations = [scale, fade]
            anim.duration = 0.25
            anim.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        star.add(anim, forKey: "twinkle")
    }
}

// Decimal units, like Finder: one decimal below 10.
private func bytes(_ v: Double) -> (String, String) {
    var v = v, u = 0
    while v >= 999.5 && u < 4 { v /= 1000; u += 1 }
    return (String(format: v < 9.95 && u > 0 ? "%.1f" : "%.0f", v), ["B", "KB", "MB", "GB", "TB"][u])
}

// Where a temperature in °C stops being fine.
private let warmAt = 80.0, hotAt = 95.0

private enum Heat {
    case fine, warm, hot

    init(_ t: Double) { self = t >= hotAt ? .hot : t >= warmAt ? .warm : .fine }

    var color: NSColor {
        switch self {
        case .fine: Ink.fine
        case .warm: Ink.warm
        case .hot: Ink.hot
        }
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// The panel's own shape. The rest of its window is clear, so the shadow follows the cut corners.
private final class Backdrop: NSView {
    override func draw(_: NSRect) { drawPanel(bounds, fill: .black) }
}

// The menu bar popover. A plain panel that only closes on an outside click, Esc or the icon,
// never on focus changes, so it can't flicker shut the way activation-based popovers do.
final class Tray: NSObject {
    var onSettings: () -> Void = {}
    var onAwake: (Bool) -> Void = { _ in }
    var onAwakeLocked: (Bool) -> Void = { _ in }

    let item: NSStatusItem
    private let glint = Glint()
    private var shown = false
    private let cpu = label("–", size: 22, weight: .bold)
    private let gpu = label("–", size: 22, weight: .bold)
    private let cpuLoad = (bar: Meter(), text: label("–", size: 11, color: Ink.dim))
    private let gpuLoad = (bar: Meter(), text: label("–", size: 11, color: Ink.dim))
    private let memory = label("–", size: 22, weight: .bold)
    private let memoryUsed = (bar: Meter(), text: label("–", size: 11, color: Ink.dim))
    private let memoryParts = ["App", "Wired", "Compressed", "Cached", "Swap", "Pressure"].map { ($0, label("–", size: 13, weight: .semibold)) }
    private let disk = label("–", size: 22, weight: .bold)
    private let diskUsed = (bar: Meter(), text: label("–", size: 11, color: Ink.dim))
    private let down = label("–", size: 22, weight: .bold)
    private let up = label("–", size: 11, color: Ink.dim)
    private let reads = DispatchQueue(label: "floe.stats", qos: .userInitiated)
    private lazy var awake = onOff(self, #selector(awakeChanged))
    private lazy var awakeLocked = onOff(self, #selector(awakeLockedChanged))
    private let permissionText = note("")
    private var permissionCard: NSView!
    private var monitors: [Any] = []
    private var timer: Timer?
    private var openedAt: TimeInterval = 0

    private lazy var panel: KeyPanel = {
        let p = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let content = makeContent()
        content.widthAnchor.constraint(equalToConstant: eva ? 340 : 300).isActive = true
        if eva {
            p.appearance = NSAppearance(named: .darkAqua)
            p.colorSpace = .sRGB // as in the switcher
            let root = Backdrop()
            pin(content, in: root)
            pin(Scanlines(cut: 12), in: root)
            p.contentView = root
        } else {
            let glass = NSVisualEffectView()
            glass.material = .menu
            glass.state = .active
            glass.maskImage = roundedMask(radius: 14)
            pin(content, in: glass)
            p.contentView = glass
        }
        return p
    }()

    // A theme change makes a new Tray, which takes over the old one's place in the menu bar.
    init(_ item: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)) {
        self.item = item
        super.init()
        item.length = eva ? 24 : NSStatusItem.squareLength // Eva's frame, and a point each side for the glint
        if #available(macOS 27, *) {
            // The menu bar opens and closes the panel like one of its menus, and draws the icon's highlight.
            item.expandedInterfaceDelegate = self
        } else {
            item.button?.target = self
            item.button?.action = #selector(toggle)
            item.button?.sendAction(on: .leftMouseDown) // open on press, like a menu
        }
        guard let button = item.button else { return }
        button.image = menuBarIcon(glint: false)
        glint.translatesAutoresizingMaskIntoConstraints = false
        button.subviews.filter { $0 is Glint }.forEach { $0.removeFromSuperview() }
        button.addSubview(glint)
        // The star's centre in the 22×18 icon is (19.5, 15), or (19.3, 15) in Classic; offsets are from the icon's centre, y pointing down.
        NSLayoutConstraint.activate([
            glint.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: eva ? 8.5 : 8.3),
            glint.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: -6),
            glint.widthAnchor.constraint(equalToConstant: 8),
            glint.heightAnchor.constraint(equalToConstant: 8),
        ])
    }

    func update(awake on: Bool, awakeLocked locked: Bool, missing: [Permission]) {
        item.button?.image = menuBarIcon(glint: on)
        glint.set(on, animated: shown) // no twinkle for the state Floe starts in
        shown = true
        _ = panel
        awake.state = on ? .on : .off
        awakeLocked.state = locked ? .on : .off
        permissionCard.isHidden = missing.isEmpty
        permissionText.stringValue = missing.contains(.accessibility)
            ? "Allow Accessibility to turn on ⌘Tab, scrolling and windows."
            : "Allow Screen Recording for window previews."
        if panel.isVisible { place() }
    }

    @objc private func toggle() {
        panel.isVisible ? close() : open()
    }

    private func open() {
        place()
        panel.orderFrontRegardless()
        panel.makeKey()
        openedAt = ProcessInfo.processInfo.systemUptime
        if #unavailable(macOS 27) { item.button?.highlight(true) }
        readStats(disk: true)
        timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.readStats(disk: false) }
        RunLoop.main.add(timer!, forMode: .common)
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
                // The click that opened the panel reaches this monitor too, just after; skip it.
                guard let self, e.timestamp > openedAt else { return }
                // On macOS 27 the menu bar keeps a click on the open item to itself, so closing on it is up to Floe.
                if #available(macOS 27, *) { close() } else if !onIcon { close() }
            }!,
            NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] e in
                guard let self else { return e }
                if e.type == .keyDown && e.keyCode == 53 { close(); return nil }
                // Clicks in our other windows (Settings) close the panel too.
                if e.type == .leftMouseDown && e.window !== panel && !onIcon { close() }
                return e
            }!,
        ]
    }

    // Before macOS 27 a click on the icon is left to toggle(); if a monitor closed the panel first, toggle would reopen it.
    // Checked by position, since the event's window isn't reliably the status button's.
    private var onIcon: Bool {
        item.button?.window?.frame.contains(NSEvent.mouseLocation) ?? false
    }

    // Closing from Floe's side (outside click, Esc, a button) also ends the menu bar's session, so its highlight goes.
    func close() {
        if #available(macOS 27, *) { item.expandedInterfaceSession?.cancel() }
        hide()
    }

    private func hide() {
        panel.orderOut(nil)
        if #unavailable(macOS 27) { item.button?.highlight(false) }
        timer?.invalidate()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func place() {
        guard let bw = item.button?.window, let screen = bw.screen else { return }
        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? .zero
        let v = screen.visibleFrame
        let x = min(max(bw.frame.midX - size.width / 2, v.minX + 8), v.maxX - size.width - 8)
        panel.setFrame(NSRect(x: x, y: bw.frame.minY - 6 - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    // Off the main thread so the panel never waits on the SMC; one serial queue so reads never overlap.
    // Free space barely moves, so it's only read when the panel opens.
    private func readStats(disk readDisk: Bool) {
        reads.async {
            let ct = Temps.cpu, gt = Temps.gpu, u = Usage.read(), m = Usage.memory, d = readDisk ? Usage.disk : nil
            DispatchQueue.main.async {
                for (field, t) in [(self.cpu, ct), (self.gpu, gt)] {
                    self.show(field, t.map { String(format: "%.0f °C", $0) } ?? "–", eva ? t.map(Heat.init) : nil)
                }
                for (load, v) in [(self.cpuLoad, u.cpu), (self.gpuLoad, u.gpu)] {
                    load.bar.value = v ?? 0
                    load.text.stringValue = v.map { String(format: "%.0f%%", $0) } ?? "–"
                }
                if let m {
                    // RAM in binary gigabytes, as macOS sizes it: 16 GB, not 17.2.
                    let gb = { (v: Double) in v / 1_073_741_824 }
                    self.show(self.memory, (String(format: "%.1f", gb(m.used)), "GB"), String(format: " of %.0f GB", gb(m.total)))
                    self.memoryUsed.bar.value = m.used / m.total * 100
                    self.memoryUsed.text.stringValue = String(format: "%.0f%%", m.used / m.total * 100)
                    let size = { (v: Double) in v < 1_073_741_824 ? String(format: "%.0f MB", v / 1_048_576) : String(format: "%.1f GB", gb(v)) }
                    for (part, v) in zip(self.memoryParts, [m.app, m.wired, m.compressed, m.cached, m.swap]) { part.1.stringValue = size(v) }
                    let (level, heat): (String, Heat) = switch m.pressure {
                    case 4: ("Critical", .hot)
                    case 2: ("Warning", .warm)
                    default: ("Normal", .fine)
                    }
                    self.show(self.memoryParts[5].1, level, heat)
                }
                if let d {
                    self.show(self.disk, bytes(d.free), " free")
                    self.diskUsed.bar.value = (1 - d.free / d.total) * 100
                    self.diskUsed.text.stringValue = String(format: "%.0f%%", (1 - d.free / d.total) * 100)
                }
                self.show(self.down, u.down.map(bytes), "/s")
                self.up.stringValue = u.up.map { let (n, unit) = bytes($0); return "\(n) \(unit)/s" } ?? "–"
            }
        }
    }

    // Colored by state. In Eva warm and hot are filled, so trouble is what you see first.
    private func show(_ field: NSTextField, _ s: String, _ heat: Heat?) {
        field.stringValue = eva ? s.uppercased() : s
        field.cell?.setAccessibilityValue(s)
        field.drawsBackground = eva && (heat == .warm || heat == .hot)
        field.backgroundColor = heat?.color
        field.textColor = field.drawsBackground ? .black : heat?.color ?? Ink.text
    }

    // A big number with its unit in small type, so speeds and sizes fit the tile.
    private func show(_ field: NSTextField, _ v: (String, String)?, _ suffix: String) {
        guard let (n, unit) = v else { return field.stringValue = "–" }
        field.attributedStringValue = text(n, 22, .bold) + text(" " + unit + suffix, 13, .semibold, Ink.dim)
    }

    private func makeContent() -> NSView {
        func meter(_ load: (bar: Meter, text: NSTextField)) -> NSView {
            load.text.alignment = .right
            load.text.widthAnchor.constraint(equalToConstant: 32).isActive = true
            return stack([load.bar, load.text], vertical: false, spacing: 6)
        }
        func tile(_ icon: String, _ title: String, _ value: NSView, _ footer: NSView, fill: Bool = true, detail: NSView? = nil) -> NSView {
            let head = stack([symbol(icon, size: 11), name(title, size: eva ? 11 : 12, weight: eva ? .medium : .regular, color: eva ? Eva.orange : Ink.dim)], vertical: false, spacing: 4)
            let body = stack([head, value, footer] + (detail.map { [$0] } ?? []), spacing: 4, align: .centerX)
            body.setCustomSpacing(8, after: value)
            body.setCustomSpacing(12, after: footer)
            if fill { footer.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true }
            detail?.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
            return Panel(body, inset: 10, tile: true)
        }
        // Each row splits its width equally between its tiles.
        func card(_ kanji: String, _ title: String, _ rows: [[NSView]]) -> NSView {
            let rows = rows.map { tiles -> NSView in
                let row = stack(tiles, vertical: false, spacing: 8)
                row.distribution = .fillEqually
                return row
            }
            let s = stack([heading(kanji, title)] + rows, spacing: 8)
            s.setCustomSpacing(10, after: s.arrangedSubviews[0])
            stretch(s)
            return Panel(s)
        }
        // Memory's breakdown: two rows of three small figures under its bar.
        func breakdown() -> NSView {
            let cells = memoryParts.map { part, value in
                stack([value, name(part, size: eva ? 10 : 11, color: Ink.dim)], spacing: 1, align: .centerX)
            }
            let rows = [Array(cells[0..<3]), Array(cells[3...])].map { row -> NSView in
                let s = stack(row, vertical: false, spacing: 4)
                s.distribution = .fillEqually
                return s
            }
            let s = stack(rows, spacing: 8)
            stretch(s)
            return s
        }
        let temps = card("温度", "Temperature and usage", [
            [tile("cpu", "CPU", cpu, meter(cpuLoad)), tile("square.3.layers.3d", "GPU", gpu, meter(gpuLoad))],
            [tile("memorychip", "Memory", memory, meter(memoryUsed), detail: breakdown())],
        ])
        let io = card("記憶・通信", "Storage and network", [[
            tile("internaldrive", "SSD", disk, meter(diskUsed)),
            tile("network", "Network", stack([symbol("arrow.down", size: 12), down], vertical: false, spacing: 3),
                 stack([symbol("arrow.up", size: 9), up], vertical: false, spacing: 3), fill: false),
        ]])

        let awakeRow = featureRow("cup.and.heat.waves.fill", "Stay awake", note("Display and Mac won't sleep."), awake, tint: .systemBrown)
        let awakeLockedRow = featureRow("lock.fill", "Stay awake when locked", note("Mac runs with the screen off."), awakeLocked, tint: .systemBrown)
        let awakeRows = stack([awakeRow, divider(), awakeLockedRow], spacing: 9)
        stretch(awakeRows)

        let review = Chip("", "Review", primary: true, height: 24, target: self, action: #selector(settings))
        permissionCard = Panel(featureRow("exclamationmark.triangle.fill", "Permissions needed", permissionText, review, tint: .systemOrange), inset: 10)

        let buttons = stack([
            Chip("設定", "Settings", symbol: "gearshape", target: self, action: #selector(settings)),
            Chip("終了", "Quit", symbol: "power", target: NSApp, action: #selector(NSApplication.terminate)),
        ], vertical: false, spacing: 8)
        buttons.distribution = .fillEqually

        let root = stack([sectionTitle("監視", "System"), temps, io, Panel(awakeRows, inset: 10), permissionCard, buttons], spacing: 8)
        root.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        for v in root.arrangedSubviews { v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -20).isActive = true }
        return root
    }

    @objc private func awakeChanged() { onAwake(awake.state == .on) }
    @objc private func awakeLockedChanged() { onAwakeLocked(awakeLocked.state == .on) }

    @objc private func settings() {
        close()
        onSettings()
    }
}

@available(macOS 27, *)
extension Tray: NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        open()
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        hide()
    }
}
