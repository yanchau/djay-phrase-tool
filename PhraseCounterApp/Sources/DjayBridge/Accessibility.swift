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

// MARK: - Per-deck screen position (2026-07-27, "one-panel-per-deck" variant)

/// Approximate on-screen bounding region of one deck's own UI elements
/// (title, artist, BPM, elapsed/remaining time, etc. — anything whose
/// label contains "Deck N"/"Platine N", same matching DeckParser's
/// `findLabeledElements` uses), read straight off AX position/size rather
/// than through the label→value dictionary that function builds, since
/// only the raw elements carry a frame. Returned in AX's own coordinate
/// space (top-down, origin top-left) — see `convertAXPointToAppKit` for
/// the flip a caller needs before using this to place an NSPanel.
///
/// Best-effort, not exact: it's a union of whatever scattered elements
/// happen to be labeled for this deck, not a single "the deck's frame" AX
/// attribute (djay doesn't expose one) — can end up wider/taller than the
/// visual turntable area if some labeled control sits elsewhere in the
/// window. Nil (not a zero rect) whenever nothing for this deck is
/// currently readable, so callers can fall back to a fixed default
/// position rather than place a panel at a nonsensical (0,0)-ish spot.
public func getDeckScreenFrame(_ app: AXUIElement, deckNumber: Int) -> CGRect? {
    var frames: [CGRect] = []
    collectDeckElementFrames(app, deckNumber: deckNumber, frames: &frames, depth: 0)
    guard let first = frames.first else { return nil }
    return frames.dropFirst().reduce(first) { $0.union($1) }
}

private func collectDeckElementFrames(_ element: AXUIElement, deckNumber: Int, frames: inout [CGRect], depth: Int) {
    let label = getLabel(element) ?? ""
    if !label.isEmpty, label.contains("Deck \(deckNumber)") || label.contains("Platine \(deckNumber)"),
       let frame = getElementFrame(element) {
        frames.append(frame)
    }
    guard depth < 6 else { return }
    for child in getChildren(element) {
        collectDeckElementFrames(child, deckNumber: deckNumber, frames: &frames, depth: depth + 1)
    }
}

private func getElementFrame(_ element: AXUIElement) -> CGRect? {
    guard let positionValue = getAttr(element, kAXPositionAttribute),
          let sizeValue = getAttr(element, kAXSizeAttribute) else { return nil }
    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
          AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: position, size: size)
}

/// AX screen coordinates are top-down (origin top-left of the PRIMARY
/// screen, y grows downward — Quartz/CoreGraphics display space).
/// NSWindow/NSScreen frames are bottom-up (origin bottom-left of the
/// primary screen, y grows upward). `NSScreen.screens.first` is always
/// the screen containing the menu bar, i.e. the one whose frame anchors
/// AppKit's whole global coordinate space at (0,0) — its height is what
/// this flip is relative to, regardless of which screen the AX point
/// itself is actually on (matches the primary-screen assumption already
/// made elsewhere in this file, e.g. `getDjayMainWindowWidth`'s width-only
/// read; a djay window on a secondary display arranged above/below the
/// primary one is a known imprecision, not handled here).
public func convertAXPointToAppKit(_ point: CGPoint) -> CGPoint {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    return CGPoint(x: point.x, y: primaryHeight - point.y)
}
