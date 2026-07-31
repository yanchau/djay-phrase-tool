import AppKit
import SwiftUI
import DjayBridge
import Combine

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // no Dock icon, no app menu — HUD-style overlay

// Launching this by double-clicking in Finder has no console attached, so the
// stderr diagnostics from findDjayPro()/checkAccessibilityPermission() below
// are invisible there — without this alert, a launch failure looked to a user
// exactly like "nothing happens," with no way to tell why short of relaunching
// from Terminal. Shown as a real alert (not just printed) so Option 2 (the
// no-Terminal path) doesn't require Terminal anyway just to see an error.
//
// Found 2026-07-24 (real-condition debugging, not a report): `NSApp.activate`
// alone is NOT reliable here — the system log showed this exact alert
// ordering front "from a non-active application" and landing BENEATH djay
// Pro's own window, invisible, with the app then stuck forever in
// `runModal()` (0% CPU, looks exactly like "nothing happens" from outside —
// this is very likely what every "blank window" / "no change" report in
// this project's history actually was, including the community thread).
// `alert.window.level = .modalPanel` forces it above regular app windows
// regardless of the activation race, instead of hoping activation alone
// wins that race.
func showFatalAlertAndExit(_ message: String) -> Never {
    NSApp.setActivationPolicy(.regular)
    let alert = NSAlert()
    alert.alertStyle = .critical
    alert.messageText = L.t("Impossible de démarrer", "Can't start")
    alert.informativeText = message
    alert.window.level = .modalPanel
    NSApp.activate(ignoringOtherApps: true)
    alert.window.makeKeyAndOrderFront(nil)
    alert.runModal()
    exit(1)
}

guard let djay = findDjayPro() else {
    showFatalAlertAndExit(L.t(
        "djay Pro ne semble pas ouvert. Ouvrez djay Pro, chargez un morceau sur une platine, puis relancez cette app.",
        "djay Pro doesn't appear to be running. Open djay Pro, load a track on a deck, then relaunch this app."
    ))
}
guard checkAccessibilityPermission(djay.element) else {
    showFatalAlertAndExit(L.t(
        "L'autorisation Accessibilité n'est pas accordée (ou n'a pas encore pris effet). Allez dans Réglages Système → Confidentialité et sécurité → Accessibilité, et vérifiez que PhraseCounterApp y est activé. Si la case est déjà cochée, décochez-la puis recochez-la, puis relancez cette app.",
        "Accessibility permission isn't granted (or hasn't taken effect yet). Go to System Settings → Privacy & Security → Accessibility, and make sure PhraseCounterApp is enabled there. If it's already checked, try unchecking and rechecking it, then relaunch this app."
    ))
}

let appState = AppState(djay: djay)
appState.startPolling()

// 2026-07-27, "one-panel-per-deck" variant — this is a separate line from
// the combined two-deck banner (one shared NSPanel): each deck now gets
// its OWN independent NSPanel, positioned above that deck in djay Pro's
// own window at launch. Direct answer to Algoriddim forum #18
// (Jay_Dizzle): "separate window per deck... positioned above its own
// deck." Kept alongside the combined-banner build, not replacing it.
//
let defaultHeight: CGFloat = 130

// Panel width: prefers the deck's own on-screen bounding width
// (`getDeckScreenFrame`, best-effort — see its doc comment in
// Accessibility.swift), clamped to a readable range; falls back to djay's
// whole main-window width if the per-deck read fails.
//
// 2026-07-28: briefly replaced with "just half the screen width" plus a
// LIVE width auto-fit that shrank the panel down to its content's exact
// measured width continuously — reverted the same day. That auto-fit
// turned out to have a real infinite-growth bug (a `Spacer`'s greedy
// fill behavior made the width MEASUREMENT self-referential — see the
// git history / CLAUDE.md for the full diagnosis), and a second attempt
// at fixing it (via `.fixedSize`) still didn't fully resolve it before
// the user asked to just revert the whole mechanism back to this simpler,
// already-proven approach: a one-time AX-based guess at launch, sized
// and repositioned freely by hand afterward (dragging/resizing is fully
// unconstrained — see `PhraseCounterPanel.constrainFrameRect`).
let djayWidth = getDjayMainWindowWidth(djay.element) ?? 640

// 2026-07-31: the per-deck width guess was capped to a flat 900pt ceiling
// regardless of screen size — real user report (Algoriddim forum,
// skymakai, forum #23): "screen resolution must be at least 1800×1169…
// it does not work on the default screen resolution of the 14" MacBook
// Pro." 900+900 = exactly his number. Root cause: `getDeckScreenFrame`'s
// per-deck bounding box can include a nearly-full-window element (djay's
// own combined/zoomed waveform view spans edge-to-edge even though it's
// specifically labeled for one deck), so `deckFrame.width` alone can come
// out close to djay's ENTIRE window width — two panels each THAT wide,
// positioned side by side above their own (much narrower) half of the
// screen, need combined room the deck's own visual area doesn't actually
// have. Capped to roughly half of djay's own window width instead of a
// flat number, so it scales down with djay's window/the screen instead of
// assuming a desktop-sized display.
func panelWidth(forDeck deckNumber: Int) -> CGFloat {
    let halfDjayWidth = djayWidth * 0.48 // slightly under half, room for a gap between the two panels
    if let deckFrame = getDeckScreenFrame(djay.element, deckNumber: deckNumber) {
        return max(320, min(halfDjayWidth, deckFrame.width))
    }
    return min(1600, max(420, djayWidth))
}

/// Places `panel` directly above `deckNumber`'s on-screen area in djay
/// Pro, horizontally centered on it — converts the deck's AX (top-down)
/// frame to AppKit's (bottom-up) coordinate space via
/// `convertAXPointToAppKit`. Falls back to `fallbackOrigin` (the previous
/// stacked-panel default position) if djay's per-deck AX frame can't be
/// read right now (e.g. no track loaded yet, or a view where those
/// elements aren't currently exposed — the same view-dependent AX
/// behavior already documented elsewhere in this project).
func positionAboveDeck(_ panel: PhraseCounterPanel, deckNumber: Int, fallbackOrigin: NSPoint) {
    guard let deckFrame = getDeckScreenFrame(djay.element, deckNumber: deckNumber) else {
        panel.setFrameOrigin(fallbackOrigin)
        return
    }
    // Was 10 — real-condition screenshot (2026-07-27) showed the panel
    // sitting close enough to the waveform that it covered djay's own bar-
    // number ruler just above it. `deckFrame.minY` is the topmost AX
    // element djay happens to expose for that deck, not necessarily the
    // very top of the visual turntable area (that ruler row may sit above
    // it, at a height that varies with djay's own layout/screen size — no
    // AX element found for it specifically). Bumped for more headroom;
    // still a guess, not a measurement — the panel is fully user-draggable
    // now (see `PhraseCounterPanel.constrainFrameRect`) if this still
    // isn't enough room on a given setup.
    let gap: CGFloat = 34
    let axAnchor = CGPoint(x: deckFrame.midX - panel.frame.width / 2, y: deckFrame.minY - gap)
    var appKitOrigin = convertAXPointToAppKit(axAnchor)
    // Clamp the AUTO-computed launch position to the visible screen —
    // found 2026-07-27 from real-condition screenshots: when a deck's
    // topmost labeled element is near the top of djay's own window, there
    // isn't `panel.frame.height` of room fully ABOVE it, so the raw
    // computed origin can land past the top of the screen entirely.
    // `PhraseCounterPanel.constrainFrameRect` now opts this panel OUT of
    // AppKit's own automatic clamping (so the user can drag it freely,
    // including flush against the very top) — which means nothing else
    // will catch an off-screen initial placement unless this does it
    // deliberately. Both decks landing at the same clamped ceiling when
    // they're both near the top of a maximized djay window is expected
    // and fine: their different X centers (each on its own deck) still
    // keep the two panels apart.
    if let screen = NSScreen.screens.first {
        appKitOrigin.y = min(appKitOrigin.y, screen.visibleFrame.maxY - panel.frame.height)
        appKitOrigin.x = min(max(appKitOrigin.x, screen.visibleFrame.minX), screen.visibleFrame.maxX - panel.frame.width)
    }
    panel.setFrameOrigin(NSPoint(x: max(0, appKitOrigin.x), y: appKitOrigin.y))
}

func makeDeckPanel(deckNumber: Int, fallbackOrigin: NSPoint) -> PhraseCounterPanel {
    let width = panelWidth(forDeck: deckNumber)
    let panel = PhraseCounterPanel(contentRect: NSRect(x: fallbackOrigin.x, y: fallbackOrigin.y, width: width, height: defaultHeight))
    panel.appearance = NSAppearance(named: .darkAqua)
    let hostingView = NSHostingView(rootView: ContentView(deckNumber: deckNumber).environmentObject(appState))
    // Without this, resizing the (plain-AppKit, not SwiftUI-lifecycle) panel
    // leaves the hosting view at its original size instead of tracking the
    // window.
    hostingView.autoresizingMask = [.width, .height]
    // Without this, NSHostingView's own intrinsic-content-size sizing fights
    // any manual `setFrame` that tries to make the window LARGER than what
    // SwiftUI's content currently wants.
    hostingView.sizingOptions = []
    panel.contentView = hostingView
    panel.orderFrontRegardless()
    positionAboveDeck(panel, deckNumber: deckNumber, fallbackOrigin: fallbackOrigin)
    return panel
}

// Fallback positions if per-deck AX frames aren't readable at launch —
// the same vertically-stacked arrangement the single combined panel used
// to default to, just as two separate windows now.
let panel1 = makeDeckPanel(deckNumber: 1, fallbackOrigin: NSPoint(x: 100, y: 100 + defaultHeight + 20))
let panel2 = makeDeckPanel(deckNumber: 2, fallbackOrigin: NSPoint(x: 100, y: 100))

// Last-resort safety net (2026-07-27): if both panels still ended up
// overlapping — e.g. both decks' AX frames sit at a similar height near
// the top of the screen AND their X centers happen to be close too, or
// the per-deck AX read failed for both and they landed on the same
// fallback — nudge panel 2 fully below panel 1 rather than leaving one
// hidden behind the other. Deliberately checked AFTER both are already
// positioned, not baked into `positionAboveDeck` itself: this is a
// cross-panel concern (each panel alone has no idea where the other
// ended up), so it belongs at the one call site that can see both.
if panel1.frame.intersects(panel2.frame) {
    panel2.setFrameOrigin(NSPoint(x: panel2.frame.origin.x, y: panel1.frame.minY - panel2.frame.height - 8))
}

// Auto-fit each panel's height to its OWN content (2026-07-25 on the
// combined panel, split per-deck 2026-07-27) — once a deck can wrap onto a
// second line (see DeckPhraseView's header comment), its true content
// height can exceed whatever that panel's window happens to be at right
// now. `ContentView` measures that true height per deck and publishes it
// via `AppState.desiredContentHeight1`/`desiredContentHeight2`; this
// resizes the matching NSPanel to match.
//
// Tracks content in BOTH directions (grow AND shrink) — grow-only was
// tried and reverted on the combined panel: never shrinking back down
// meant the panel ratcheted taller permanently the first time either deck
// briefly needed two lines. `.debounce` on `DispatchQueue.main` (not
// `RunLoop.main` — AppKit's mouse-tracking loop runs in `.eventTracking`
// mode, which `RunLoop.main` as a Combine scheduler doesn't tick in, so a
// drag would silently stall the debounce until `mouseUp`) coalesces a
// burst of layout jitter into one resize instead of many. Kept as
// top-level `var`s so they aren't deallocated.
func makeHeightObserver(panel: PhraseCounterPanel, publisher: Published<Double?>.Publisher) -> AnyCancellable {
    publisher
        .compactMap { $0 }
        .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
        .sink { naturalHeight in
            guard !ResizeState.isDragging else { return }
            let breathingRoom: CGFloat = 4
            let target = max(panel.minSize.height, CGFloat(naturalHeight) + breathingRoom)
            guard abs(target - panel.frame.height) > 1 else { return }
            var frame = panel.frame
            let delta = target - frame.height
            frame.origin.y -= delta // keep the panel's top edge fixed, grow/shrink from the bottom
            frame.size.height = target
            // `animate: false` — a real-condition screenshot on the combined
            // panel once caught it mid-grow, with djay Pro's own UI bleeding
            // through where the animation hadn't finished covering yet.
            // Instant resize removes the window where that can happen.
            panel.setFrame(frame, display: true, animate: false)
        }
}
var heightObserver1: AnyCancellable? = makeHeightObserver(panel: panel1, publisher: appState.$desiredContentHeight1)
var heightObserver2: AnyCancellable? = makeHeightObserver(panel: panel2, publisher: appState.$desiredContentHeight2)

// No width auto-fit — tried 2026-07-28, reverted the same day after a
// real infinite-growth bug (see `panelWidth(forDeck:)`'s comment above).
// Width is set once at launch and otherwise left to manual
// dragging/resizing, which is fully free (`PhraseCounterPanel
// .constrainFrameRect`).

// Ctrl+Option+1/2 — chosen as an uncommon modifier combo unlikely to collide
// with djay Pro's, a DAW's, or macOS's own shortcuts. Hardcoded for v1; a
// settings UI (future) would live in AppState + a small preferences view.
let hotkeys = HotkeyMonitor(bindings: [
    HotkeyMonitor.Binding(keyCode: 18 /* kVK_ANSI_1 */, modifiers: [.control, .option]) {
        appState.calibrateDownbeat(deck: 1)
    },
    HotkeyMonitor.Binding(keyCode: 19 /* kVK_ANSI_2 */, modifiers: [.control, .option]) {
        appState.calibrateDownbeat(deck: 2)
    },
])
hotkeys.start()

signal(SIGINT) { _ in exit(0) }

app.run()
