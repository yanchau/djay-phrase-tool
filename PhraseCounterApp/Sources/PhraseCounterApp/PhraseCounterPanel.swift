import AppKit

/// Floating, non-activating panel — stays above djay Pro without stealing
/// focus or key-window status from it.
final class PhraseCounterPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            // `.resizable` added 2026-07-20 (drag any edge/corner to
            // resize) — borderless windows have no title bar to carry
            // resize controls, but `.resizable` alone still enables edge/
            // corner drag-resizing on a borderless window in AppKit.
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        // Was 200 — taller than this panel's own default height (130),
        // which meant AppKit silently inflated a freshly-created panel to
        // 200pt tall before anything else ran. Found 2026-07-27 chasing the
        // "two panels stacked/overlapping at launch" report: the fallback
        // positions in main.swift assumed the still-130pt default height
        // when spacing the two panels apart, so the silent 200pt inflation
        // ate into that margin. Lowered below the real default so it only
        // ever floors a genuinely too-small resize, never the initial size.
        minSize = NSSize(width: 320, height: 90)
    }

    // Needed so SwiftUI controls (the 16/32 picker) can respond to clicks.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // This is a floating HUD overlay meant to sit directly on top of djay
    // Pro wherever the user wants, including flush against — or slightly
    // past — the very top of the screen, to hug a deck positioned near the
    // top of a maximized djay window. AppKit's default window constraining
    // otherwise clamps BOTH manual window-background dragging and any
    // programmatic `setFrame`/`setFrameOrigin` call back onto the screen's
    // "visible" area below the menu bar.
    //
    // Found 2026-07-27 from real-condition screenshots: two panels
    // auto-positioned above decks near the top of djay's window both got
    // silently clamped down to nearly the same spot (read as "stacked,
    // one invisible"), and the user separately reported not being able to
    // drag a panel any higher — it "repositioned itself automatically."
    // Same root cause, both symptoms: returning the frame unmodified opts
    // this panel out of that constraining entirely.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
