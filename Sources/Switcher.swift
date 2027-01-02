import AppKit
import ScreenCaptureKit

struct Win {
    let id: CGWindowID
    let title: String
    let onScreen: Bool
    let fullScreen: Bool
    var image: CGImage?
}

final class Switcher {
    static let shared = Switcher()

    private(set) var apps: [NSRunningApplication] = []
    private(set) var sel = 0
    private(set) var wsel = 0
    private var wins: [pid_t: [Win]] = [:]
    private var scWindows: [SCWindow] = []
    private var captured: Set<CGWindowID> = []
    private var axCounts: [pid_t: Int] = [:]
    private var windowPicked = false
    private var active = false
    private var session = 0
    private var mru: [pid_t] = []

    private lazy var view = SwitcherView()
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.colorSpace = .sRGB // each display's own would flicker after the panel moves to another one
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = view
        return p
    }()

    init() {
        if let front = NSWorkspace.shared.frontmostApplication { mru = [front.processIdentifier] }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            mru.removeAll { $0 == app.processIdentifier }
            mru.insert(app.processIdentifier, at: 0)
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.mru.removeAll { $0 == app.processIdentifier }
        }
    }

    var selected: NSRunningApplication? { apps.indices.contains(sel) ? apps[sel] : nil }
    var selectedWindows: [Win] { selected.map { windows($0.processIdentifier) } ?? [] }
    func windows(_ pid: pid_t) -> [Win] { wins[pid] ?? [] }
    // Window list from ScreenCaptureKit covers every Space; AX is the fallback without Screen Recording.
    func count(_ pid: pid_t) -> Int { wins[pid]?.count ?? axCounts[pid] ?? 0 }

    func begin(backward: Bool) {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let byPid = Dictionary(running.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        apps = mru.compactMap { byPid[$0] } + running.filter { !mru.contains($0.processIdentifier) }
        guard !apps.isEmpty else { return }
        active = true
        session += 1
        sel = apps.count > 1 ? (backward ? apps.count - 1 : 1) : 0
        wsel = 0
        windowPicked = false
        wins = [:]
        axCounts = [:]
        loadCounts()
        loadWindows()
        // A quick ⌘Tab tap switches without flashing the panel.
        let s = session
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [self] in
            if active && session == s { show() }
        }
    }

    func step(_ d: Int) {
        guard active else { return begin(backward: d < 0) }
        sel = (sel + d + apps.count) % apps.count
        wsel = 0
        windowPicked = false
        captureSelected()
        refresh()
    }

    func stepWindow(_ d: Int) {
        let n = selectedWindows.count
        guard active, n > 0 else { return }
        wsel = (wsel + d + n) % n
        windowPicked = true
        refresh()
    }

    func select(_ i: Int) {
        sel = i
        wsel = 0
        windowPicked = false
        commit()
    }

    func selectWindow(_ i: Int) {
        wsel = i
        windowPicked = true
        commit()
    }

    func commit() {
        guard active, let app = selected else { return }
        let picked = windowPicked && selectedWindows.indices.contains(wsel) ? selectedWindows[wsel].id : nil
        close()
        if let picked, let win = axWindow(app, picked) {
            AXUIElementPerformAction(win, kAXRaiseAction as CFString)
            win.set(kAXMainAttribute, kCFBooleanTrue)
            activate(app, allWindows: false)
        } else {
            activate(app) // windows on another Space aren't reachable over AX; activating jumps there
        }
    }

    func cancel() { close() }

    func quitSelected() {
        guard active, let app = selected else { return }
        app.terminate()
        apps.remove(at: sel)
        if apps.isEmpty { return close() }
        sel = min(sel, apps.count - 1)
        wsel = 0
        captureSelected()
        refresh()
    }

    func closeWindow() {
        guard active, let app = selected, selectedWindows.indices.contains(wsel),
              let win = axWindow(app, selectedWindows[wsel].id),
              let button: AXUIElement = win.get(kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
        wins[app.processIdentifier]?.remove(at: wsel)
        wsel = max(0, min(wsel, selectedWindows.count - 1))
        refresh()
    }

    private func axWindow(_ app: NSRunningApplication, _ id: CGWindowID) -> AXUIElement? {
        AXUIElementCreateApplication(app.processIdentifier).windows.first { $0.windowID == id }
    }

    private func close() {
        active = false
        panel.orderOut(nil)
        // Thumbnails are only worth their memory while the switcher is up; hand it back to the system.
        wins = [:]
        scWindows = []
        captured = []
        malloc_zone_pressure_relief(nil, 0)
    }

    private func activate(_ app: NSRunningApplication, allWindows: Bool = true) {
        if app.isHidden { app.unhide() }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        // Like ⌥ on native ⌘Tab: bring back a minimized window if that's all the app has.
        let all = ax.standardWindows ?? []
        if !all.isEmpty, all.allSatisfy({ $0.get(kAXMinimizedAttribute) == true }) {
            all[0].set(kAXMinimizedAttribute, kCFBooleanFalse)
        }
        app.activate(options: allWindows ? .activateAllWindows : [])
        // activate() from a background app can be refused (cooperative activation), AX can't.
        ax.set(kAXFrontmostAttribute, kCFBooleanTrue)
    }

    private func loadCounts() {
        let pids = apps.map(\.processIdentifier), s = session
        DispatchQueue.global(qos: .userInteractive).async {
            var result = [Int](repeating: 0, count: pids.count)
            result.withUnsafeMutableBufferPointer { buf in
                DispatchQueue.concurrentPerform(iterations: pids.count) { i in
                    buf[i] = AXUIElementCreateApplication(pids[i]).standardWindows?.count ?? 0
                }
            }
            DispatchQueue.main.async { [self] in
                guard session == s else { return }
                axCounts = Dictionary(uniqueKeysWithValues: zip(pids, result))
                // With Screen Recording, wait for the full window list: AX can't see other Spaces.
                if !CGPreflightScreenCaptureAccess() { dropWindowless { self.axCounts[$0, default: 0] > 0 } }
                refresh()
            }
        }
    }

    private func loadWindows() {
        guard CGPreflightScreenCaptureAccess() else { return } // previews are opt-in from Settings
        let pids = Set(apps.map(\.processIdentifier)), s = session
        let screens = NSScreen.screens.map(\.frame.size)
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
            // Real windows on other Spaces have titles; offscreen helper windows don't.
            // Background tabs are windows too, but they belong to no Space (minimized windows still do).
            let found = content.windows.filter {
                $0.windowLayer == 0 && $0.frame.width > 80 && $0.frame.height > 60 && !($0.title ?? "").isEmpty
                    && pids.contains($0.owningApplication?.processID ?? 0) && hasSpace($0.windowID)
            }
            // Apps like Notes keep a closed window around, title and Space included. AX lists every open window on the
            // current Spaces, minimized and hidden ones too, so an offscreen one it doesn't list is closed.
            // ponytail: one closed on a Space you've since left still shows, AX can't tell it from an open one there.
            var open: [pid_t: Set<CGWindowID>?] = [:]
            let offscreen = found.filter { w in
                guard !w.isOnScreen else { return false }
                guard let pid = w.owningApplication?.processID, hasSpace(w.windowID, currentSpaces) else { return true }
                if open[pid] == nil {
                    let ax: [AXUIElement]? = AXUIElementCreateApplication(pid).get(kAXWindowsAttribute)
                    open.updateValue(ax.map { Set($0.map(\.windowID)) }, forKey: pid)
                }
                // nil means AX failed (app busy), not that the window is closed.
                guard let ids = open[pid] ?? nil else { return true }
                return ids.contains(w.windowID)
            }
            let ordered = found.filter(\.isOnScreen) + offscreen
            var byPid: [pid_t: [Win]] = [:]
            for w in ordered {
                byPid[w.owningApplication!.processID, default: []].append(
                    Win(id: w.windowID, title: w.title ?? "", onScreen: w.isOnScreen, fullScreen: screens.contains(w.frame.size)))
            }
            let listed = byPid
            await MainActor.run {
                guard self.session == s else { return }
                self.wins = listed
                self.dropWindowless { listed[$0] != nil }
                self.scWindows = ordered
                self.captureSelected()
                self.refresh()
            }
        }
    }

    // Thumbnails are captured only for the app you land on, so a ⌘Tab costs a few captures, not every window.
    private func captureSelected() {
        guard let pid = selected?.processIdentifier else { return }
        let todo = scWindows.filter { $0.owningApplication?.processID == pid && !captured.contains($0.windowID) }
        captured.formUnion(todo.map(\.windowID))
        let s = session
        for w in todo {
            Task {
                let cfg = SCStreamConfiguration()
                let scale = min(2 * thumbSize.width / w.frame.width, 2 * thumbSize.height / w.frame.height, 2)
                cfg.width = Int(w.frame.width * scale)
                cfg.height = Int(w.frame.height * scale)
                cfg.showsCursor = false
                cfg.ignoreShadowsSingleWindow = true
                guard let img = try? await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: cfg) else { return }
                let id = w.windowID
                await MainActor.run {
                    guard self.session == s, let i = self.wins[pid]?.firstIndex(where: { $0.id == id }) else { return }
                    self.wins[pid]![i].image = img
                    if pid == self.selected?.processIdentifier { self.refresh() }
                }
            }
        }
    }

    private func show() {
        refresh()
        panel.orderFrontRegardless()
    }

    // An app with no windows anywhere (Finder after you close its last one) isn't worth a stop in ⌘Tab.
    // Hidden apps keep their windows, so ⌘Tab still brings them back.
    private func dropWindowless(_ hasWindows: (pid_t) -> Bool) {
        let current = selected
        apps.removeAll { !hasWindows($0.processIdentifier) }
        guard !apps.isEmpty else { return close() }
        // Keep the selection on the same app, not the same slot.
        if let current, let i = apps.firstIndex(of: current) {
            sel = i
        } else {
            sel = min(sel, apps.count - 1)
            wsel = 0
            windowPicked = false
            captureSelected()
        }
    }

    private func refresh() {
        guard active else { return }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let v = screen.visibleFrame
        let size = view.update(from: self, maxWidth: v.width * 0.95)
        // Too many apps for the screen: shrink the whole thing rather than wrap.
        let scale = min(1, v.width * 0.95 / size.width)
        let w = size.width * scale, h = size.height * scale
        panel.setFrame(NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h), display: false)
        view.bounds = NSRect(origin: .zero, size: size)
        view.needsDisplay = true
    }
}

private let thumbSize = CGSize(width: 194, height: 113)

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> Unmanaged<CFArray>

let currentSpaces: Int32 = 5, allSpaces: Int32 = 7

func hasSpace(_ id: CGWindowID, _ mask: Int32 = allSpaces) -> Bool {
    let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), mask, [id] as CFArray).takeRetainedValue()
    return CFArrayGetCount(spaces) > 0
}

final class SwitcherView: NSView {
    // Metrics in points.
    private let margin: CGFloat = 20, tileH: CGFloat = 104, cardGap: CGFloat = 11
    private var tileW: CGFloat { eva ? 104 : 100 }
    private var tileGap: CGFloat { eva ? 10 : 14 }
    private var rowPadX: CGFloat { eva ? 12 : 8 }
    private var rowPadY: CGFloat { eva ? 6 : 4 }
    private let cardPad: CGFloat = 12, headerH: CGFloat = 47, thumbW: CGFloat = 220, thumbH: CGFloat = 161, thumbGap: CGFloat = 10
    private var cardH: CGFloat { cardPad + headerH + thumbH + 19 }
    private let hintW: CGFloat = 300, hintH: CGFloat = 27, hintGap: CGFloat = 9

    private var apps: [NSRunningApplication] = []
    private var counts: [Int] = []
    private var marks: [Mark] = []
    private var sel = 0
    private var wins: [Win] = []
    private var firstWin = 0
    private var wsel = 0
    private var rowRect = CGRect.zero, cardRect = CGRect.zero, hintRect = CGRect.zero
    private var tileRects: [CGRect] = []
    private var thumbRects: [CGRect] = []

    private enum Mark { case none, fullScreen, elsewhere }

    override var isFlipped: Bool { true }

    func update(from s: Switcher, maxWidth: CGFloat) -> CGSize {
        apps = s.apps
        sel = s.sel
        wsel = s.wsel
        counts = apps.map { s.count($0.processIdentifier) }
        marks = apps.map {
            let w = s.windows($0.processIdentifier)
            if w.contains(where: \.fullScreen) { return .fullScreen }
            return !w.isEmpty && !w.contains(where: \.onScreen) ? .elsewhere : .none
        }
        let all = s.selectedWindows
        let fit = max(1, Int((maxWidth - 2 * margin - 2 * cardPad + thumbGap) / (thumbW + thumbGap)))
        firstWin = wsel >= fit ? wsel - fit + 1 : 0
        wins = Array(all.dropFirst(firstWin).prefix(fit))

        let rowW = 2 * rowPadX + CGFloat(apps.count) * tileW + CGFloat(max(0, apps.count - 1)) * tileGap
        let cardW = wins.isEmpty ? 244 : 2 * cardPad + CGFloat(wins.count) * thumbW + CGFloat(wins.count - 1) * thumbGap
        let w = max(rowW, cardW, hintW) + 2 * margin
        let rowY = margin + cardH + cardGap
        // Whole points keep the outlines sharp on a 1x display.
        rowRect = CGRect(x: ((w - rowW) / 2).rounded(), y: rowY, width: rowW, height: tileH + 2 * rowPadY)
        tileRects = apps.indices.map {
            CGRect(x: rowRect.minX + rowPadX + CGFloat($0) * (tileW + tileGap), y: rowY + rowPadY, width: tileW, height: tileH)
        }
        // The card floats over the selected app, kept within the row.
        let center = tileRects.indices.contains(sel) ? tileRects[sel].midX : w / 2
        let lo = min(rowRect.minX, (w - cardW) / 2), hi = max(rowRect.maxX - cardW, (w - cardW) / 2)
        let shownH = wins.isEmpty ? cardPad + headerH : cardH
        cardRect = CGRect(x: min(max(center - cardW / 2, lo), hi).rounded(), y: rowY - cardGap - shownH, width: cardW, height: shownH)
        thumbRects = wins.indices.map {
            CGRect(x: cardRect.minX + cardPad + CGFloat($0) * (thumbW + thumbGap), y: cardRect.minY + cardPad + headerH, width: thumbW, height: thumbH)
        }
        hintRect = CGRect(x: ((w - hintW) / 2).rounded(), y: rowRect.maxY + hintGap, width: hintW, height: hintH)
        return CGSize(width: w, height: hintRect.maxY + margin)
    }

    override func draw(_: NSRect) {
        guard apps.indices.contains(sel) else { return }
        surface(rowRect)
        for (i, app) in apps.enumerated() { drawTile(app, tileRects[i], selected: i == sel, mark: marks[i]) }
        drawCard(apps[sel], count: counts[sel])
        surface(hintRect, cut: 6, radius: hintH / 2)
        drawHint()
    }

    private func drawTile(_ app: NSRunningApplication, _ r: CGRect, selected: Bool, mark: Mark) {
        if selected { highlight(r) }
        let size: CGFloat = selected ? 72 : 64
        let icon = CGRect(x: r.midX - size / 2, y: r.minY + 48 - size / 2, width: size, height: size)
        app.icon?.draw(in: icon)
        let corner = CGPoint(x: icon.maxX - 5, y: icon.minY + 6) // icons carry ~8% transparent padding
        switch mark {
        case .fullScreen:
            let r = CGRect(x: corner.x - 5, y: corner.y - 5, width: 10, height: 10)
            Ink.accent.setFill()
            eva ? r.fill() : NSBezierPath(ovalIn: r).fill()
        case .elsewhere: glyph("macwindow", in: CGRect(x: corner.x - 8, y: corner.y - 8, width: 16, height: 16), fill: Ink.accent)
        case .none: break
        }
        write(caps(app.localizedName ?? ""), in: CGRect(x: r.minX + 4, y: r.minY + 84, width: r.width - 8, height: 16),
              selected ? 12 : 11, selected ? strong : .regular, selected ? Ink.title : Ink.dim, shrinkTo: 9, align: .center)
    }

    private func drawCard(_ app: NSRunningApplication, count: Int) {
        surface(cardRect)
        let x = cardRect.minX + cardPad, top = cardRect.minY + cardPad
        app.icon?.draw(in: CGRect(x: x, y: top + 14, width: 18, height: 18))
        let textW = cardRect.width - 2 * cardPad - 56
        let subtitle = wins.indices.contains(wsel - firstWin) ? wins[wsel - firstWin].title : ""
        let nameY = subtitle.isEmpty ? top + 14 : top + 6
        write(caps(app.localizedName ?? ""), in: CGRect(x: x + 28, y: nameY, width: textW, height: 18), 13, strong, Ink.title, shrinkTo: 10)
        if !subtitle.isEmpty {
            write(subtitle, in: CGRect(x: x + 28, y: top + 23, width: textW, height: 16), 11, .regular, Ink.dim)
        }
        let c = CGRect(x: cardRect.maxX - cardPad - 20, y: top + 13, width: 20, height: 20)
        if eva {
            outline(NSBezierPath(rect: c.insetBy(dx: border / 2, dy: border / 2)), Eva.line)
        } else {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(ovalIn: c).fill()
        }
        write("\(count)", in: c.insetBy(dx: 3, dy: 0).offsetBy(dx: 0, dy: 3), 11, .semibold, Ink.dim, shrinkTo: 8, align: .center)

        for (i, (w, r)) in zip(wins, thumbRects).enumerated() {
            let selected = i == wsel - firstWin
            if selected { highlight(r) }
            let area = CGRect(x: r.minX + 8, y: r.minY + 8, width: r.width - 16, height: 125)
            (eva ? .black : NSColor.labelColor.withAlphaComponent(0.05)).setFill()
            rounded(area, eva ? 0 : 8).fill()
            if let img = w.image {
                let iw = CGFloat(img.width), ih = CGFloat(img.height)
                let s = min((area.width - 12) / iw, (area.height - 12) / ih)
                let ir = CGRect(x: area.midX - iw * s / 2, y: area.midY - ih * s / 2, width: iw * s, height: ih * s)
                NSGraphicsContext.saveGraphicsState()
                if !eva { rounded(ir, 6).addClip() }
                NSImage(cgImage: img, size: .zero).draw(in: ir)
                NSGraphicsContext.restoreGraphicsState()
                let state = w.fullScreen ? "arrow.up.left.and.arrow.down.right" : w.onScreen ? nil : "macwindow"
                if let state { glyph(state, in: CGRect(x: (ir.minX + 6).rounded(), y: (ir.maxY - 22).rounded(), width: 16, height: 16), fill: eva ? Eva.orange : .black.withAlphaComponent(0.45)) }
            } else {
                app.icon?.draw(in: CGRect(x: area.midX - 24, y: area.midY - 24, width: 48, height: 48))
            }
            write(w.title, in: CGRect(x: r.minX + 8, y: r.minY + 139, width: r.width - 16, height: 16),
                  11, !eva ? .semibold : selected ? .bold : .regular, !eva || selected ? Ink.title : Ink.dim, align: .center)
        }
    }

    private func drawHint() {
        func part(_ name: String, _ keys: String) -> NSAttributedString { text(caps(name) + "  ", 11, .regular, Ink.dim) + text(caps(keys), 11, strong, Ink.title) }
        let left = part("Apps", "⌘Tab"), right = part("Windows", "⌘ `")
        let mid = hintRect.midX, y = hintRect.midY - left.size().height / 2
        left.draw(at: CGPoint(x: mid - 14 - left.size().width, y: y))
        right.draw(at: CGPoint(x: mid + 14, y: y))
        (eva ? Eva.line : .separatorColor).setFill()
        CGRect(x: mid, y: hintRect.minY + 7, width: 1, height: hintH - 14).fill()
    }

    private func highlight(_ r: CGRect) {
        Ink.accent.withAlphaComponent(eva ? 0.13 : 0.14).setFill()
        if eva {
            r.fill(using: .sourceOver)
            return outline(NSBezierPath(rect: r.insetBy(dx: border / 2, dy: border / 2)), Eva.orange)
        }
        let path = rounded(r.insetBy(dx: 0.75, dy: 0.75), 12)
        path.fill()
        outline(path, Ink.accent.withAlphaComponent(0.85), 1.5)
    }

    private func caps(_ s: String) -> String { eva ? s.uppercased() : s }

    private func surface(_ r: CGRect, cut corner: CGFloat = 12, radius: CGFloat = 18) {
        if eva { return drawPanel(r, cut: corner, flipped: true) }
        let path = rounded(r, radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.shadowColor = .black.withAlphaComponent(0.14)
        shadow.set()
        cardFill.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        outline(path, .separatorColor, 0.5)
    }

    private func glyph(_ symbol: String, in r: CGRect, fill: NSColor) {
        fill.setFill()
        rounded(r, eva ? 0 : 4).fill()
        let cfg = NSImage.SymbolConfiguration(pointSize: 8, weight: .bold).applying(.init(paletteColors: [eva ? .black : .white]))
        guard let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
        img.draw(in: CGRect(x: r.midX - img.size.width / 2, y: r.midY - img.size.height / 2, width: img.size.width, height: img.size.height))
    }

    // Text too wide for its box first shrinks, down to `least`, then loses its middle.
    private func write(_ s: String, in r: CGRect, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor, shrinkTo least: CGFloat? = nil, align: NSTextAlignment = .left) {
        let para = NSMutableParagraphStyle()
        para.alignment = align
        para.lineBreakMode = .byTruncatingMiddle
        var font = face(size, weight), r = r
        if eva, let least {
            let w = (s as NSString).size(withAttributes: [.font: font]).width
            if w > r.width {
                let full = font.ascender
                font = face(max(least, (size * r.width / w * 2).rounded(.down) / 2), weight)
                r.origin.y += (full - font.ascender).rounded() // same baseline as its neighbors
            }
        }
        (s as NSString).draw(in: r, withAttributes: [.font: font, .foregroundColor: c, .paragraphStyle: para])
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if let i = tileRects.firstIndex(where: { $0.contains(p) }) { Switcher.shared.select(i) }
        else if let i = thumbRects.firstIndex(where: { $0.contains(p) }) { Switcher.shared.selectWindow(firstWin + i) }
    }
}

private let cardFill = NSColor(name: nil) {
    $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.16, alpha: 0.97) : NSColor(white: 0.995, alpha: 0.97)
}
