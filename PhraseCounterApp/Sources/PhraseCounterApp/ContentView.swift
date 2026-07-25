import SwiftUI
import AppKit

/// Two thin horizontal bars (deck 1 above deck 2), replacing the previous
/// tall side-by-side columns — see DeckPhraseView's header comment for why
/// (2026-07-24 community feedback: the old shape blocked too much of
/// djay Pro's own screen during a live set).
///
/// Rebuilt 2026-07-25 (`impeccable`/`adapt`, native pass) around a single
/// root cause behind three reported bugs at once — elements vanishing on
/// resize (not just at first open), hover tooltips clipped depending on
/// window size, and the overlap between the close/resize controls and the
/// 16/32 picker:
///
/// 1. The previous `ScrollView([.horizontal, .vertical])` wrapper offered
///    its content an effectively UNBOUNDED width on the horizontal axis
///    (that's what lets a ScrollView scroll). `DeckPhraseView`'s
///    `ViewThatFits` — which decides how many secondary countdowns fit —
///    needs a real, finite width to decide against. Given infinite width it
///    always "fits" the largest variant, which then silently overflowed
///    into the scrollable range and got clipped by the panel's own edge —
///    invisible, since this borderless HUD shows no scrollbar. That's the
///    exact "disappears on resize, was fine at first open" symptom: at
///    open, the panel happened to be wide enough for the real content to
///    coincide with what ViewThatFits (wrongly) rendered; shrinking the
///    window broke that coincidence.
/// 2. `.cornerRadius(...)` is a CLIPPING modifier (it's `clipShape` under
///    the hood) — applying it to the content stack clips every descendant's
///    rendered output to the panel's current bounds, including hover
///    tooltips rendered as `.overlay()`s deep inside `DeckPhraseView`. No
///    direction a tooltip could grow in was safe once the panel itself
///    got small enough.
///
/// Fix for both: give the content a real, bounded WIDTH
/// (`.frame(width: geo.size.width, ...)`) so `ViewThatFits` measures
/// against the truth on the horizontal axis. Swap the clip-based rounded
/// background for a shape-drawn one (`RoundedRectangle(...).fill(...)` as
/// the background, no `.cornerRadius()` call) so the panel still LOOKS
/// rounded without clipping anything that overflows it, like a tooltip.
///
/// Second pass, same day: dropping the ScrollView entirely (as the first
/// version of this fix did) traded the width bug for a height bug — once
/// `DeckPhraseView` can wrap onto a second line (see its header comment,
/// point 2 of the 2026-07-25 refinements), a deck's real content can be
/// taller than whatever height the window happens to be at, and with no
/// scroll fallback at all, the SECOND deck's row was getting silently cut
/// off at the bottom instead. Restored a `ScrollView`, but **vertical
/// only** this time — unlike the original `[.horizontal, .vertical]`
/// version, a vertical-only ScrollView still gives its content a bounded,
/// real WIDTH (only the vertical axis is left unbounded), so `ViewThatFits`
/// keeps measuring correctly; it just also stops silently swallowing
/// height overflow the way removing it entirely would.
///
/// Third pass, same day: a scrollbar-only fallback is real but not
/// discoverable on a borderless HUD glanced at mid-mix (`showsIndicators:
/// false`, deliberately, so the panel doesn't show a distracting scroll
/// track at rest) — real-condition screenshots showed deck 2 simply cut off
/// with no visible hint that scrolling would reveal it. Added auto-fit:
/// `ContentHeightKey` measures the content's true intrinsic height (before
/// the `minHeight` fill-the-window stretch below), reported up through
/// `AppState.desiredContentHeight`; `main.swift` resizes the `NSPanel`'s
/// actual height to match. Tried GROW-ONLY first, reverted the same day —
/// see `main.swift`'s comment on `heightObserver` for why (it ratcheted the
/// panel taller permanently after the first two-line moment, which blocked
/// too much of djay Pro for the rest of the session — worse than the
/// jitter risk it was meant to avoid).
/// Reports the content's true intrinsic height (measured before the
/// `minHeight` fill-the-window stretch is applied) up to `ContentView`, so
/// it can ask `main.swift` to grow the actual `NSPanel` when content needs
/// more room than the window currently has. See the header comment above.
private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ContentView: View {
    @EnvironmentObject var appState: AppState

    /// Reserved on the trailing edge of the content so the 16/32 picker
    /// never sits directly under the close button (top-right) or resize
    /// handle (bottom-right) — both are absolutely positioned corner
    /// overlays on the panel as a whole, independent of which deck row is
    /// underneath them. Found 2026-07-25: at the previous layout the
    /// picker's natural position butted right up against both controls.
    private let controlReserve: CGFloat = 30

    var body: some View {
        // Same live-scaling principle as before (2026-07-20): one `scale`
        // factor from whichever of width/height is more constraining, so
        // resizing the window actually grows/shrinks the content instead
        // of just adding empty margin.
        //
        // Tried width-only 2026-07-25 (theory: height feeding into `scale`
        // could loop with the height auto-fit below). Reverted immediately
        // — real-condition testing showed it broke height-driven resizing
        // outright (font size stopped changing when only height changed)
        // and made the 2-line layout trigger MORE often, not less, since a
        // short window no longer capped `scale` down. See
        // `Tokens.baselineBannerHeight`'s comment for the full account.
        GeometryReader { geo in
            let widthScale = geo.size.width / Tokens.baselineBannerWidth
            let heightScale = geo.size.height / Tokens.baselineBannerHeight
            let scale = min(Tokens.maxScale, max(Tokens.minScale, min(widthScale, heightScale)))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    DeckPhraseView(
                        scale: scale,
                        deckNumber: 1,
                        info: appState.deck1Info,
                        position: appState.deck1Position,
                        calibrationSource: appState.deck1CalibrationSource,
                        structureInfo: appState.deck1StructureInfo,
                        currentSection: appState.deck1CurrentSection,
                        upcomingTransition: appState.deck1UpcomingTransition,
                        upcomingCue: appState.deck1UpcomingCue,
                        upcomingExit: appState.deck1UpcomingExit,
                        nextPhraseBar: appState.deck1NextPhraseBar,
                        elapsed: appState.deck1Elapsed,
                        pressPlayIn: appState.deck1PressPlayIn,
                        beatsPerPhrase: $appState.deck1BeatsPerPhrase
                    )
                    Divider()
                        .background(Tokens.textSecondary.opacity(0.2))
                    DeckPhraseView(
                        scale: scale,
                        deckNumber: 2,
                        info: appState.deck2Info,
                        position: appState.deck2Position,
                        calibrationSource: appState.deck2CalibrationSource,
                        structureInfo: appState.deck2StructureInfo,
                        currentSection: appState.deck2CurrentSection,
                        upcomingTransition: appState.deck2UpcomingTransition,
                        upcomingCue: appState.deck2UpcomingCue,
                        upcomingExit: appState.deck2UpcomingExit,
                        nextPhraseBar: appState.deck2NextPhraseBar,
                        elapsed: appState.deck2Elapsed,
                        pressPlayIn: appState.deck2PressPlayIn,
                        beatsPerPhrase: $appState.deck2BeatsPerPhrase
                    )
                }
                .padding(.trailing, controlReserve * scale)
                // `minHeight`, not `height` (2026-07-25) — fills the window
                // when content is shorter (the common case), but lets the
                // ScrollView take over instead of clipping when a wrapped
                // two-line deck needs more room than the window currently has.
                .frame(width: geo.size.width, alignment: .top)
                .background(
                    // Measures the TRUE content height at this point —
                    // width-bounded, but before the minHeight stretch below
                    // artificially inflates it to fill the window. Placed
                    // in `.background` so it doesn't affect layout, only
                    // reports it.
                    GeometryReader { contentProxy in
                        Color.clear.preference(key: ContentHeightKey.self, value: contentProxy.size.height)
                    }
                )
                .frame(minHeight: geo.size.height, alignment: .top)
                .background(
                    RoundedRectangle(cornerRadius: 10 * scale)
                        .fill(Tokens.surface)
                )
                .overlay(
                    // Hairline edge (2026-07-24 feedback) — gives the panel
                    // a definite boundary against djay's own colorful,
                    // unpredictable waveform behind it, instead of relying
                    // on background opacity alone. A stroke, not a clip — it
                    // doesn't cut off anything that overflows the shape.
                    RoundedRectangle(cornerRadius: 10 * scale)
                        .strokeBorder(Tokens.stroke, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.5), radius: 8 * scale, y: 2 * scale)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onPreferenceChange(ContentHeightKey.self) { height in
                appState.desiredContentHeight = Double(height)
            }
            .overlayPreferenceValue(HoverTipPreferenceKey.self) { request in
                // Attached HERE — outside the ScrollView, at the panel's
                // own outermost geometry — so it is structurally exempt
                // from any inner clipping (the ScrollView's viewport, any
                // future `.clipShape`). This is what makes the fix
                // definitive rather than another heuristic: it isn't
                // guessing which direction is safe, it's rendered where
                // nothing can cut it off in the first place.
                TooltipOverlay(request: request, panelSize: geo.size)
            }
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(4)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                        .allowsHitTesting(false) // purely visual — ResizeHandle below owns the mouse events
                    ResizeHandle()
                        .frame(width: 26, height: 26)
                }
                .padding(6)
                .help(L.t("Glisser pour redimensionner (agrandir ou réduire)", "Drag to resize (bigger or smaller)"))
            }
            .overlay(alignment: .topTrailing) {
                // The panel is a borderless NSPanel (deliberate — no title
                // bar for a HUD), so it has no native close button either.
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(5)
                        .background(.black.opacity(0.75), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .help(L.t("Quitter", "Quit"))
            }
        }
        .background(Tokens.background)
        .preferredColorScheme(.dark)
    }
}
