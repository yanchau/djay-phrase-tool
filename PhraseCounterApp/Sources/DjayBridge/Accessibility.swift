import Cocoa
import ApplicationServices

// MARK: - Stderr helper

public func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

// MARK: - Find djay Pro

public struct DjayApp {
    public let element: AXUIElement
    public let pid: pid_t
}

public func findDjayPro() -> DjayApp? {
    let apps = NSWorkspace.shared.runningApplications
    guard let djay = apps.first(where: {
        $0.bundleIdentifier?.contains("algoriddim") == true ||
        $0.localizedName?.contains("djay") == true
    }) else {
        printError("❌ djay Pro is not running")
        return nil
    }
    let pid = djay.processIdentifier
    printError("✅ Found djay Pro (PID: \(pid))")
    return DjayApp(element: AXUIElementCreateApplication(pid), pid: pid)
}

// MARK: - Check accessibility permission

public func checkAccessibilityPermission(_ app: AXUIElement) -> Bool {
    var value: AnyObject?
    let result = AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &value)
    if result == .cannotComplete || result == .apiDisabled {
        printError("❌ Accessibility permission not granted!")
        printError("   Go to: System Settings → Privacy & Security → Accessibility")
        printError("   Add Terminal.app (or your terminal emulator)")
        return false
    }
    return true
}

// MARK: - AX Helpers

public func getAttr(_ element: AXUIElement, _ attr: String) -> AnyObject? {
    var value: AnyObject?
    let result = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
    return result == .success ? value : nil
}

public func getChildren(_ element: AXUIElement) -> [AXUIElement] {
    guard let children = getAttr(element, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
    return children
}

public func getRole(_ element: AXUIElement) -> String? {
    return getAttr(element, kAXRoleAttribute) as? String
}

public func getLabel(_ element: AXUIElement) -> String? {
    return getAttr(element, kAXDescriptionAttribute) as? String
}

public func getValue(_ element: AXUIElement) -> String? {
    return getAttr(element, kAXValueAttribute) as? String
}

public func getTitle(_ element: AXUIElement) -> String? {
    return getAttr(element, kAXTitleAttribute) as? String
}

// MARK: - Window geometry

/// djay Pro's own main window width, in screen points — used by
/// PhraseCounterApp (2026-07-25) to size its floating panel to match djay's
/// window on launch, so the banner opens wide enough to show everything
/// without the user needing to resize it first. Falls back to the first
/// window in `kAXWindowsAttribute` if djay doesn't expose a focused main
/// window at launch time (e.g. no track loaded yet). Only the width is
/// read — the panel's position isn't tied to djay's, so no coordinate-space
/// conversion (AX is top-down, AppKit is bottom-up) is needed here.
public func getDjayMainWindowWidth(_ app: AXUIElement) -> CGFloat? {
    // `as!` here is provably safe, not a crash risk (2026-07-25 —
    // initially suspected as the cause of an "opens then closes
    // immediately" crash, tried switching to `as?`, but the compiler
    // rejects that: "conditional downcast to CoreFoundation type
    // 'AXUIElement'/'AXValue' will always succeed." The real crash was
    // elsewhere — see `DeckPhraseView.beatsSuffix`'s doc comment — an
    // `Int(Double)` overflow trap found via the actual macOS crash
    // report. Left as `as!` since that's what the compiler requires here.
    var windowRef: AnyObject?
    let window: AXUIElement?
    if AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &windowRef) == .success,
       let ref = windowRef {
        window = (ref as! AXUIElement)
    } else if let windows = getAttr(app, kAXWindowsAttribute) as? [AXUIElement], let first = windows.first {
        window = first
    } else {
        window = nil
    }
    guard let window, let sizeValue = getAttr(window, kAXSizeAttribute) else { return nil }
    var size = CGSize.zero
    guard AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
    return size.width
}
