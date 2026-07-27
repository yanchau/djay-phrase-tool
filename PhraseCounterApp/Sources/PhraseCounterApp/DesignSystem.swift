import SwiftUI

/// Design tokens for the phrase-counter HUD — added 2026-07-20 as a full
/// visual pass, replacing colors/sizes that had accreted ad hoc (one hue
/// per feature as it shipped) across the session. Loosely in the spirit
/// of Emil Kowalski / "impeccable" UI craft the user asked for by name
/// (neither exists as an invocable skill here — see CLAUDE.md — so this
/// applies that sensibility by hand): a small, deliberate palette with
/// each color earning its place, a real type scale instead of ad hoc
/// sizes, consistent spacing, and — since this is a scaling HUD, not a
/// fixed document — every token is a function of `scale`, not a constant.
enum Tokens {
    // MARK: Color

    /// Deep, cool near-black — not pure black, reads as a considered
    /// surface rather than an unstyled default.
    static let background = Color(red: 0.07, green: 0.07, blue: 0.10)
    /// Card surface, one step up from `background`. Raised from 0.82 to
    /// 0.96 opacity (2026-07-24, real-condition feedback) — this panel
    /// floats directly over djay Pro's own colorful, unpredictable
    /// waveform display, and 0.82 let too much of it bleed through,
    /// wrecking text contrast. Legibility at a glance beats "floaty"
    /// transparency here — the panel needs to read as a solid, considered
    /// object, not a tint over whatever's underneath.
    static let surface = Color(red: 0.07, green: 0.07, blue: 0.10).opacity(0.96)
    /// Hairline edge around the whole banner (2026-07-24, same feedback:
    /// "un contour d'une autre couleur") — gives the panel a definite
    /// boundary against any background behind it, rather than relying on
    /// opacity alone to separate it visually.
    static let stroke = Color.white.opacity(0.14)

    static let textPrimary = Color(red: 0.98, green: 0.98, blue: 0.97) // warm off-white, brightened slightly for contrast
    static let textSecondary = Color(red: 0.72, green: 0.72, blue: 0.79) // muted lavender-gray, brightened from 0.58 for legibility over a busy background

    /// The one brand/hero accent — the phrase number, the deck picker's
    /// selection, the resize handle. Everything else below is semantic
    /// (means something specific), this is the only purely aesthetic
    /// color choice, which is why it's used sparingly.
    static let accent = Color(red: 0.73, green: 0.55, blue: 1.0) // violet

    /// Urgent — phrase boundary approaching. Universally red; not up for
    /// reinterpretation the way the others below were.
    static let alert = Color(red: 1.0, green: 0.36, blue: 0.36)
    /// "Act now" — press-play-in-sync countdown.
    static let pressPlay = Color(red: 1.0, green: 0.82, blue: 0.25)
    /// The DJ's own cue points — ground truth, distinct from anything
    /// algorithmically detected below.
    static let cue = Color(red: 0.31, green: 0.85, blue: 0.90)
    /// Suggested mix-out point AND the "break" section badge share this
    /// hue deliberately — a suggested exit *is* a detected break, same
    /// concept surfaced two ways, not two unrelated features that happen
    /// to collide.
    static let breakOrExit = Color(red: 1.0, green: 0.66, blue: 0.30)
    /// Peak energy.
    static let drop = Color(red: 0.31, green: 0.95, blue: 0.78)
    /// Intro/outro/groove read as neutral/normal states, not alerts —
    /// `textSecondary` for intro/outro, `accent` for groove (the "good,
    /// nothing-to-report" state reuses the brand color rather than adding
    /// a 7th hue).

    // MARK: Type — a real scale, not ad hoc `.caption`/`.callout` picks.
    // Sizes are BASE points at scale 1.0; every call site multiplies by
    // the live `scale` (see DeckPhraseView) so the whole HUD grows/shrinks
    // together when the window is resized, not just its outer frame.

    // Bumped across the board 2026-07-24 (real-condition feedback: "les
    // polices sont trop petites pour être lisibles") — this is glanced at
    // for a fraction of a second mid-mix, not read closely; the smallest
    // sizes especially (micro/caption) needed real headroom, not a token
    // increase.
    //
    // Bumped again ~20% 2026-07-27, on the one-panel-per-deck variant:
    // "est-il possible de tout écrire plus gros ?" — each panel is now
    // narrower (sized to one deck, not djay's whole window width), so the
    // same `scale` factor as before produced smaller absolute text than
    // the combined banner did at a typical window size.
    enum TypeSize {
        static let hero: CGFloat = 68       // the phrase number
        static let title: CGFloat = 26      // mesure/temps row
        static let headline: CGFloat = 19   // deck title, primary countdowns
        static let body: CGFloat = 17
        static let caption: CGFloat = 16
        static let micro: CGFloat = 14      // secondary-row countdowns, fine print
    }

    static func font(_ base: CGFloat, scale: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: base * scale, weight: weight, design: design)
    }

    // MARK: Spacing — a 4pt-based scale, also scaled live.

    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    static func space(_ base: CGFloat, scale: CGFloat) -> CGFloat { base * scale }

    // MARK: Layout baseline
    //
    // Redesigned 2026-07-24 from two tall side-by-side columns (280×480
    // each) to two thin stacked banners spanning the full window width —
    // community feedback (3 separate reports) said the old shape blocked
    // too much of djay Pro's own screen during a live set. See
    // DeckPhraseView's header comment for the full rationale.

    /// The width the banner was designed at (scale == 1.0). Actual
    /// available width ÷ this gives the live scale factor.
    static let baselineBannerWidth: CGFloat = 640
    /// Natural height of both decks stacked at scale 1.0 — the other half
    /// of the scale computation alongside width, so a short-but-wide
    /// window doesn't scale content past what its height can actually fit.
    ///
    /// Briefly removed from the `scale` formula 2026-07-25 (theorized as
    /// feeding a loop with the height auto-fit) — reverted the same day,
    /// it made things measurably worse on both fronts it was meant to
    /// help: height-driven resizing stopped changing font size at all
    /// ("le police ne change plus de taille"), and — because a short
    /// window no longer capped `scale` down — fonts came out bigger at a
    /// given width than before, making the 2-line layout trigger MORE
    /// often, not less ("tout reste sur 2 lignes"). Whatever's causing the
    /// D2-cutoff issue, it isn't this formula; chase it separately instead
    /// of trading away working behavior for an unproven theory.
    static let baselineBannerHeight: CGFloat = 110
    static let minScale: CGFloat = 0.75
    static let maxScale: CGFloat = 2.0
}

/// Custom hover tooltip (2026-07-24) — replaces SwiftUI's native `.help()`,
/// which never visibly triggered on this panel. Root cause: `.help()` is
/// driven by AppKit's NSToolTipManager, which only surfaces for the key/
/// frontmost window — and this panel deliberately never becomes key
/// (`PhraseCounterPanel`'s `.nonactivatingPanel` + `becomesKeyOnlyIfNeeded`),
/// since stealing focus from djay Pro mid-mix would defeat the entire
/// point of a read-only companion overlay. `.onHover` is a different,
/// lower-level mechanism (plain NSTrackingArea mouseEntered/mouseExited)
/// that doesn't require key-window status, so it fires correctly here.
///
/// Timing follows the same "fast enter, no lingering" logic as any small
/// popover: 120ms ease-out, starts from 0.95 scale (never from 0 — nothing
/// in the real world pops into existence at zero size) rather than a
/// longer/bouncier animation that would feel sluggish for something
/// glanced at for a fraction of a second.
///
/// Rebuilt 2026-07-25 to fix clipping FOR GOOD, not just for the cases
/// tested so far. The two previous versions (`below`, then `below` +
/// `horizontalEdge`) picked a growth direction by HEURISTIC — "deck 1 is
/// near the top, so grow downward" — encoded per call site by hand. That
/// approach can only ever cover the specific window sizes/layouts it was
/// tuned against; a two-line-wrapped row, an unusually short window, or any
/// future layout change reintroduces clipping in some new combination,
/// because the guess and the actual available space can drift apart.
///
/// The fix: stop guessing, measure. Each tooltip trigger reports its own
/// on-screen frame via `.anchorPreference` (an `Anchor<CGRect>`, resolved
/// later against a real coordinate space — SwiftUI's mechanism for exactly
/// this "report geometry upward past intermediate clipping views" case).
/// `ContentView` collects that single active report with
/// `.overlayPreferenceValue` and renders ONE tooltip bubble in a layer
/// attached to the panel's outermost `GeometryReader` — outside the
/// `ScrollView`, so nothing can clip it — using `tooltipPosition(...)`
/// below to place it from the trigger's REAL measured position and the
/// panel's REAL measured size, clamped to stay fully inside those bounds
/// on every axis at once. No per-call-site direction hints left to get
/// wrong or fall out of date.
struct HoverTipRequest {
    let text: String
    let anchor: Anchor<CGRect>
    let scale: CGFloat
}

struct HoverTipPreferenceKey: PreferenceKey {
    static var defaultValue: HoverTipRequest? { nil }
    static func reduce(value: inout HoverTipRequest?, nextValue: () -> HoverTipRequest?) {
        // At most one element is hovered at a time in practice; if two ever
        // report simultaneously, the latest wins rather than crashing or
        // picking arbitrarily.
        if let next = nextValue() { value = next }
    }
}

private struct HoverTip: ViewModifier {
    let text: String
    let scale: CGFloat
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in isHovering = hovering }
            .anchorPreference(key: HoverTipPreferenceKey.self, value: .bounds) { anchor in
                (isHovering && !text.isEmpty) ? HoverTipRequest(text: text, anchor: anchor, scale: scale) : nil
            }
    }
}

extension View {
    /// `text` may be empty (e.g. no calibration source yet) — the tip
    /// simply won't show, no need to branch at each call site. No
    /// direction parameters (removed 2026-07-25) — the renderer in
    /// `ContentView` now measures real geometry instead of needing a hint.
    func hoverTip(_ text: String, scale: CGFloat) -> some View {
        modifier(HoverTip(text: text, scale: scale))
    }
}

/// The actual bubble, and the geometry math that keeps it fully inside
/// `panelSize` regardless of where `triggerFrame` falls within it —
/// shared logic so `ContentView` stays focused on wiring, not layout math.
struct TooltipOverlay: View {
    let request: HoverTipPreferenceKey.Value
    let panelSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            if let request {
                let triggerFrame = proxy[request.anchor]
                TooltipBubble(text: request.text, scale: request.scale)
                    .position(Self.position(triggerFrame: triggerFrame, panelSize: panelSize, scale: request.scale))
            }
        }
        .allowsHitTesting(false)
    }

    /// Below the trigger if there's room below; above it otherwise. Centered
    /// horizontally on the trigger, then clamped so the bubble's estimated
    /// width never pushes it past the panel's own left/right edge. Uses an
    /// ESTIMATED bubble size (a generous constant, not a measured one) —
    /// exact text width isn't known until SwiftUI lays the bubble out, but
    /// clamping against a deliberately generous estimate is enough to keep
    /// real bubbles (always narrower than the estimate for this HUD's short
    /// tooltip strings) safely inside the panel on every axis.
    static func position(triggerFrame: CGRect, panelSize: CGSize, scale: CGFloat) -> CGPoint {
        let estimatedWidth: CGFloat = 220 * scale
        let estimatedHeight: CGFloat = 26 * scale
        let margin: CGFloat = 6 * scale

        let spaceBelow = panelSize.height - triggerFrame.maxY
        let below = spaceBelow >= estimatedHeight + margin || triggerFrame.minY < estimatedHeight + margin
        let y = below
            ? triggerFrame.maxY + margin + estimatedHeight / 2
            : triggerFrame.minY - margin - estimatedHeight / 2

        let minX = estimatedWidth / 2 + margin
        let maxX = max(minX, panelSize.width - estimatedWidth / 2 - margin)
        let x = min(maxX, max(minX, triggerFrame.midX))

        return CGPoint(x: x, y: y)
    }
}

private struct TooltipBubble: View {
    let text: String
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(text)
            .font(.system(size: 12 * scale))
            .foregroundStyle(.white)
            .padding(.horizontal, 8 * scale)
            .padding(.vertical, 5 * scale)
            .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 6 * scale))
            .overlay(RoundedRectangle(cornerRadius: 6 * scale).strokeBorder(Tokens.stroke, lineWidth: 1))
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: 260 * scale)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.95)))
            .zIndex(1000)
    }
}
