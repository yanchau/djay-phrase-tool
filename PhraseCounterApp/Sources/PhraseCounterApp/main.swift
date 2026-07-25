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

// Height dropped from 520 to 160, then to 130 (2026-07-24) — the panel is
// now two thin stacked banners instead of two tall columns, and each
// banner is now a single responsive row instead of two stacked rows (see
// DeckPhraseView's header comment for why: community feedback that the old
// shape blocked too much of djay Pro's own screen). The panel is resizable
// regardless (see the visible resize affordance in ContentView), this just
// makes the out-of-the-box size match the new shape without needing to
// resize immediately.
//
// Width now matches djay Pro's own window (2026-07-25, real-condition
// feedback: at the previous fixed 640pt, some secondary countdowns opened
// already cut off at the right edge — content overflowed into the
// ScrollView's horizontal scroll range, which has no visible indicator on
// this borderless panel, so it just looked like missing/broken info rather
// than "scroll right to see it"). Falls back to 640 if djay's window frame
// can't be read (e.g. no window yet at launch), clamped to a sane range so
// a very small/large djay window doesn't produce an unusable panel.
let djayWidth = getDjayMainWindowWidth(djay.element) ?? 640
let panelWidth = min(1600, max(560, djayWidth))
let panel = PhraseCounterPanel(contentRect: NSRect(x: 100, y: 100, width: panelWidth, height: 130))
panel.appearance = NSAppearance(named: .darkAqua)
let hostingView = NSHostingView(rootView: ContentView().environmentObject(appState))
// Without this, resizing the (plain-AppKit, not SwiftUI-lifecycle) panel
// leaves the hosting view at its original size instead of tracking the
// window — added 2026-07-20 alongside making the panel `.resizable`.
hostingView.autoresizingMask = [.width, .height]
// Without this, NSHostingView's own intrinsic-content-size sizing fights
// any manual `setFrame` that tries to make the window LARGER than what
// SwiftUI's content currently wants — found 2026-07-20 debugging the
// resize handle: shrinking worked (with jitter, itself a symptom of this
// same fight), growing silently did nothing, both explained by the
// hosting view snapping the window back toward its own preferred size
// right after our code set it bigger.
hostingView.sizingOptions = []
panel.contentView = hostingView
panel.orderFrontRegardless()

// Auto-fit the panel's height to content (2026-07-25) — once a deck can
// wrap onto a second line (see DeckPhraseView's header comment), its true
// content height can exceed whatever the window happens to be at.
// `ContentView` measures that true height and publishes it via
// `AppState.desiredContentHeight`; this resizes the actual NSPanel to
// match.
//
// Was GROW-ONLY at first, reverted the same day: never shrinking back down
// meant the panel ratcheted taller and stayed there permanently the first
// time ANY track briefly needed two lines, for the rest of the session —
// "ça cache trop djay Pro maintenant, c'est toujours sur 2 lignes." A panel
// that only ever grows is just as disruptive to the "compact HUD" goal as
// one that shrinks unpredictably, maybe more so since it compounds over a
// whole set. Now tracks content in BOTH directions — the debounce below is
// what keeps that from feeling twitchy. Kept as a top-level `var` (like
// `panel`/`hotkeys` above) so it isn't deallocated — a local `let` inside
// no enclosing scope here would be released immediately, silently dropping
// the subscription.
// `.debounce` (2026-07-25) — without it, every ~60Hz layout tick that
// nudges the measured content height by a fraction of a point (normal
// text-layout jitter, not a real size change) would queue its own
// `setFrame` animation, competing with the next one. 150ms is short enough
// to still feel responsive right after a track/layout change, long enough
// to coalesce a burst of jitter into one resize instead of many.
//
// `DispatchQueue.main`, not `RunLoop.main` (found via `impeccable`'s audit,
// at the user's request to verify this fix) — AppKit runs its
// mouse-tracking loop (`mouseDown`→`mouseDragged`→`mouseUp`) in
// `.eventTracking` run loop mode, not `.default`. `RunLoop.main` as a
// Combine scheduler only ticks in `.default` mode (and `RunLoop
// .SchedulerOptions` offers no way to opt into `.common` mode — tried,
// doesn't compile, Combine doesn't expose that init), so the debounce timer
// would silently stall for the entire drag and fire all at once right
// after `mouseUp` — harmless in that it wouldn't fight the drag itself, but
// it could still produce one extra height "snap" immediately after the
// user lets go. `DispatchQueue.main` isn't tied to run loop modes the same
// way — GCD's main-queue delivery keeps working during a tracking loop —
// so the debounce (and the `ResizeState.isDragging` guard below) keeps
// evaluating throughout the drag instead of stalling until it ends.
var heightObserver: AnyCancellable?
heightObserver = appState.$desiredContentHeight
    .compactMap { $0 }
    .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
    .sink { naturalHeight in
        // Stand down during a manual drag (see `ResizeState`'s doc comment)
        // — the drag's own `setFrame` calls already own the frame for its
        // duration; fighting them here is what made resizing feel broken.
        guard !ResizeState.isDragging else { return }
        let breathingRoom: CGFloat = 4
        let target = max(panel.minSize.height, CGFloat(naturalHeight) + breathingRoom)
        guard abs(target - panel.frame.height) > 1 else { return }
        var frame = panel.frame
        let delta = target - frame.height
        frame.origin.y -= delta // keep the panel's top edge fixed, grow/shrink from the bottom
        frame.size.height = target
        // `animate: false` (2026-07-25, was `true`) — a real-condition
        // screenshot caught the panel mid-GROW: deck 2's second line
        // partially visible with djay Pro's own pitch-fader readout
        // bleeding through underneath it, exactly where the ~0.25s grow
        // animation hadn't finished covering yet. Looked exactly like "the
        // line doesn't appear," when it was actually mid-transition.
        // Instant resize removes the whole window where that can happen.
        panel.setFrame(frame, display: true, animate: false)
    }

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
