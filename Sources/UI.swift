import AppKit

// The look: black, orange structure, a colored fill only for a state, and kanji next to English, never instead of it.
// See docs/DESIGN.md.
enum Eva {
    static let orange = color("ff9a1f") // structure, keys, what's selected; warm
    static let ember = color("b0702a")  // kanji and quiet labels: orange, dimmed but still readable
    static let line = color("583916")   // rules, outlines, empty meter segments
    static let blue = color("3ea8e0")   // load and usage
    static let green = color("5be08a")  // fine
    static let red = color("e8302a")    // hot, error
    static let text = color("e9e6e0")
    static let dim = color("9a958c")
    static let panel = color("0b0907")
    static let backing = NSColor.black.withAlphaComponent(0.7) // behind the Dock and the menu bar: dark, but still glass
}

func color(_ hex: String) -> NSColor {
    let v = Int(hex, radix: 16) ?? 0
    return NSColor(srgbRed: CGFloat(v >> 16 & 0xff) / 255, green: CGFloat(v >> 8 & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
}

func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedSystemFont(ofSize: size, weight: weight) }

func text(_ s: String, _ size: CGFloat = 12, _ weight: NSFont.Weight = .regular, _ c: NSColor = Eva.text) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.font: mono(size, weight), .foregroundColor: c])
}

func + (a: NSAttributedString, b: NSAttributedString) -> NSAttributedString {
    let s = NSMutableAttributedString(attributedString: a)
    s.append(b)
    return s
}

// A section's name. VoiceOver gets only the English, as in name().
func heading(_ kanji: String, _ name: String) -> NSTextField {
    let l = NSTextField(labelWithAttributedString: text(kanji + " ", 11, .semibold, Eva.ember) + text(name.uppercased(), 11, .bold, Eva.orange))
    l.cell?.setAccessibilityValue(name)
    return l
}

// A box with its top-left and bottom-right corners cut at 45°.
func cut(_ r: NSRect, _ c: CGFloat, flipped: Bool = false) -> NSBezierPath {
    let (top, bottom) = flipped ? (r.minY, r.maxY) : (r.maxY, r.minY), d = flipped ? -c : c
    let p = NSBezierPath()
    p.move(to: NSPoint(x: r.minX + c, y: top))
    p.line(to: NSPoint(x: r.maxX, y: top))
    p.line(to: NSPoint(x: r.maxX, y: bottom + d))
    p.line(to: NSPoint(x: r.maxX - c, y: bottom))
    p.line(to: NSPoint(x: r.minX, y: bottom))
    p.line(to: NSPoint(x: r.minX, y: top - d))
    p.close()
    return p
}

// Every border is this wide; only the rules between rows are thinner. A path to outline starts half of it inside its box.
let border: CGFloat = 2

func outline(_ p: NSBezierPath, _ c: NSColor) {
    p.lineWidth = border
    c.setStroke()
    p.stroke()
}

// The one surface everything is built on: near-black with an outline.
func drawPanel(_ r: NSRect, cut c: CGFloat = 12, fill: NSColor = Eva.panel, flipped: Bool = false) {
    let p = cut(r.insetBy(dx: border / 2, dy: border / 2), c, flipped: flipped)
    fill.setFill()
    p.fill()
    outline(p, Eva.line)
}

final class Panel: NSView {
    private let corner: CGFloat

    init(_ content: NSView, inset: CGFloat = 12, cut corner: CGFloat = 12) {
        self.corner = corner
        super.init(frame: .zero)
        pin(content, in: self, inset: inset)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_: NSRect) { drawPanel(bounds, cut: corner) }
}

// A state: black text on its color.
final class Badge: NSView {
    private let fill: NSColor, words: NSAttributedString

    init(_ kanji: String, _ name: String, _ fill: NSColor) {
        self.fill = fill
        words = text("\(kanji) \(name.uppercased())", 11, .bold, .black)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(name)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: ceil(words.size().width) + 14, height: 20) }

    override func draw(_: NSRect) {
        fill.setFill()
        bounds.fill()
        words.draw(at: NSPoint(x: 7, y: bounds.midY - words.size().height / 2))
    }
}

// A slanted segment bar, ▰▰▰▱▱.
private func drawMeter(_ r: NSRect, _ percent: Double, _ c: NSColor, segments: Int) {
    let step = r.width / CGFloat(segments), slant = min(r.height * 0.5, step * 0.35)
    let lit = percent <= 0 ? 0 : max(1, Int((percent / 100 * Double(segments)).rounded()))
    for i in 0..<segments {
        let x = r.minX + CGFloat(i) * step, w = step - 2
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x, y: r.minY))
        p.line(to: NSPoint(x: x + w - slant, y: r.minY))
        p.line(to: NSPoint(x: x + w, y: r.maxY))
        p.line(to: NSPoint(x: x + slant, y: r.maxY))
        p.close()
        (i < lit ? c : Eva.line.withAlphaComponent(0.55)).setFill()
        p.fill()
    }
}

// How busy something is, in percent. Blue, because blue is load.
final class Meter: NSView {
    var value = 0.0 {
        didSet {
            setAccessibilityValue(value)
            if value != oldValue { needsDisplay = true }
        }
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
        setAccessibilityValue(value)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 8) }

    override func draw(_: NSRect) { drawMeter(bounds, value, Eva.blue, segments: max(10, Int(bounds.width / 9))) }
}

// An on/off switch. A checkbox underneath, which brings the keyboard, focus and VoiceOver support of NSSwitch.
final class Switch: NSButton {
    init(target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        setButtonType(.switch)
        title = ""
        self.target = target
        self.action = action
        cell?.setAccessibilityRole(.button) // what NSSwitch says it is
        cell?.setAccessibilitySubrole(.switch)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 40, height: 20) }

    override func draw(_: NSRect) {
        let on = state == .on, dimmed: CGFloat = isEnabled ? 1 : 0.35
        let p = cut(bounds.insetBy(dx: border / 2, dy: border / 2), 5, flipped: isFlipped)
        Eva.orange.withAlphaComponent((isHighlighted ? 0.24 : on ? 0.12 : 0) * dimmed).setFill()
        p.fill()
        outline(p, (on ? Eva.orange : Eva.line).withAlphaComponent(dimmed))
        (on ? Eva.orange : Eva.ember).withAlphaComponent(dimmed).setFill()
        cut(NSRect(x: on ? bounds.maxX - 20 : 4, y: 4, width: 16, height: bounds.height - 8), 3, flipped: isFlipped).fill()
    }

    override var isEnabled: Bool { didSet { if isEnabled != oldValue { window?.invalidateCursorRects(for: self) } } }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { cut(bounds, 5, flipped: isFlipped).fill() }
}

// Every button: outlined with small cuts. The one to press is orange, the rest are quiet.
final class Chip: NSButton {
    private let words: NSAttributedString, primary: Bool

    init(_ kanji: String, _ name: String, primary: Bool = false, height: CGFloat = 32, target: AnyObject?, action: Selector) {
        self.primary = primary
        let word = text(name.uppercased(), 12, primary ? .bold : .medium, primary ? Eva.orange : Eva.dim)
        words = kanji.isEmpty ? word : text(kanji + " ", 12, .semibold, primary ? Eva.orange : Eva.ember) + word
        super.init(frame: .zero)
        title = name
        isBordered = false
        self.target = target
        self.action = action
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: ceil(words.size().width) + 22, height: NSView.noIntrinsicMetric) }

    override func draw(_: NSRect) {
        let p = cut(bounds.insetBy(dx: border / 2, dy: border / 2), 6, flipped: isFlipped), s = words.size()
        Eva.orange.withAlphaComponent(isHighlighted ? 0.24 : primary ? 0.12 : 0).setFill()
        p.fill()
        outline(p, primary ? Eva.orange : Eva.line)
        words.draw(at: NSPoint(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { cut(bounds, 6, flipped: isFlipped).fill() }
}

// Faint scanlines over a whole window, like a CRT. Never takes a click.
final class Scanlines: NSView {
    private let corner: CGFloat

    init(cut corner: CGFloat = 0) {
        self.corner = corner
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func draw(_ r: NSRect) {
        cut(bounds, corner).addClip()
        NSColor.black.withAlphaComponent(0.15).setFill()
        for y in stride(from: (r.minY / 3).rounded(.down) * 3, to: r.maxY, by: 3) { NSRect(x: r.minX, y: y, width: r.width, height: 1).fill(using: .sourceOver) }
    }
}

func label(_ s: String, size: CGFloat = 12, weight: NSFont.Weight = .regular, color: NSColor = Eva.text) -> NSTextField {
    let l = NSTextField(labelWithString: s)
    l.font = mono(size, weight)
    l.textColor = color
    return l
}

// A name is drawn in capitals, but VoiceOver gets it in normal case: it may spell capitals out.
// For a text field or a button it asks the cell, not the view.
func name(_ s: String, size: CGFloat = 12, weight: NSFont.Weight = .regular, color: NSColor = Eva.text) -> NSTextField {
    let l = label(s.uppercased(), size: size, weight: weight, color: color)
    l.cell?.setAccessibilityValue(s)
    return l
}

func note(_ s: String) -> NSTextField {
    let l = NSTextField(wrappingLabelWithString: s)
    l.font = mono(11)
    l.textColor = Eva.dim
    return l
}

func symbol(_ name: String, size: CGFloat = 13, color: NSColor = Eva.ember, in v: NSImageView = NSImageView()) -> NSImageView {
    v.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
    v.symbolConfiguration = .init(pointSize: size, weight: .medium)
    v.contentTintColor = color
    return v
}

func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 8, align: NSLayoutConstraint.Attribute? = nil) -> NSStackView {
    let s = NSStackView(views: views)
    s.orientation = vertical ? .vertical : .horizontal
    s.spacing = spacing
    s.alignment = align ?? (vertical ? .leading : .centerY)
    return s
}

// Make every arranged view as wide as its vertical stack.
func stretch(_ s: NSStackView) {
    for v in s.arrangedSubviews { v.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }
}

func pin(_ v: NSView, in parent: NSView, inset: CGFloat = 0) {
    v.translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(v)
    NSLayoutConstraint.activate([
        v.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
        v.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset),
        v.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
        v.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
    ])
}

// A thin rule that starts after the row's glyph.
func divider() -> NSView {
    let b = NSBox()
    b.boxType = .custom
    b.borderWidth = 0
    b.fillColor = Eva.line
    b.translatesAutoresizingMaskIntoConstraints = false
    let v = NSView()
    v.addSubview(b)
    NSLayoutConstraint.activate([
        b.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 34),
        b.trailingAnchor.constraint(equalTo: v.trailingAnchor),
        b.topAnchor.constraint(equalTo: v.topAnchor),
        b.bottomAnchor.constraint(equalTo: v.bottomAnchor),
        b.heightAnchor.constraint(equalToConstant: 1),
    ])
    return v
}

// Glyph, title and detail on the left, a control on the right.
func featureRow(_ icon: String, _ title: String, _ detail: NSTextField, _ accessory: NSView) -> NSView {
    let img = symbol(icon, size: 15)
    img.widthAnchor.constraint(equalToConstant: 24).isActive = true
    let words = stack([name(title, weight: .bold), detail], spacing: 1)
    words.setContentHuggingPriority(.defaultLow, for: .horizontal)
    words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    accessory.setContentHuggingPriority(.required, for: .horizontal)
    accessory.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = stack([img, words, accessory], vertical: false, spacing: 10)
    row.distribution = .fill
    return row
}

func sectionTitle(_ kanji: String, _ name: String) -> NSView {
    let pad = stack([heading(kanji, name)])
    pad.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 0, right: 0)
    return pad
}

enum Permission: String, CaseIterable {
    case accessibility, screenRecording

    var granted: Bool { self == .accessibility ? AXIsProcessTrusted() : CGPreflightScreenCaptureAccess() }

    // Clears Floe's own entry before asking. An entry left by another build still looks switched on in
    // System Settings but doesn't apply to this one, and macOS only prompts for apps it has no entry for.
    func request() {
        Permission.reset(self == .accessibility ? "Accessibility" : "ScreenCapture")
        if self == .accessibility {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        } else {
            CGRequestScreenCaptureAccess()
        }
    }

    static func reset(_ service: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", service, Bundle.main.bundleIdentifier!]
        p.standardOutput = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}
