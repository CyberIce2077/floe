import AppKit

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ el: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

extension AXUIElement {
    func get<T>(_ attr: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attr as CFString, &v) == .success else { return nil }
        return v as? T
    }

    func set(_ attr: String, _ value: CFTypeRef) {
        AXUIElementSetAttributeValue(self, attr as CFString, value)
    }

    var windows: [AXUIElement] { self.get(kAXWindowsAttribute) ?? [] }

    // An app's real windows. macOS calls a standard window a dialog while it's minimized or its app is hidden.
    // nil means AX failed (app busy), not that it has no windows.
    var standardWindows: [AXUIElement]? {
        let all: [AXUIElement]? = get(kAXWindowsAttribute)
        return all?.filter {
            let subrole: String? = $0.get(kAXSubroleAttribute)
            return subrole == kAXStandardWindowSubrole
                || subrole == kAXDialogSubrole && ($0.get(kAXMinimizedAttribute) == true || get(kAXHiddenAttribute) == true)
        }
    }

    var windowID: CGWindowID {
        var id: CGWindowID = 0
        _ = _AXUIElementGetWindow(self, &id)
        return id
    }

    // AX coordinates: origin at top-left of the primary screen.
    var frame: CGRect? {
        get {
            guard let p: AXValue = get(kAXPositionAttribute), let s: AXValue = get(kAXSizeAttribute) else { return nil }
            var pt = CGPoint.zero, sz = CGSize.zero
            AXValueGetValue(p, .cgPoint, &pt)
            AXValueGetValue(s, .cgSize, &sz)
            return CGRect(origin: pt, size: sz)
        }
        set {
            guard var r = newValue else { return }
            let size = AXValueCreate(.cgSize, &r.size)!, pos = AXValueCreate(.cgPoint, &r.origin)!
            // Size twice: a window can't grow past the screen edge until it has moved.
            set(kAXSizeAttribute, size)
            set(kAXPositionAttribute, pos)
            set(kAXSizeAttribute, size)
        }
    }
}
