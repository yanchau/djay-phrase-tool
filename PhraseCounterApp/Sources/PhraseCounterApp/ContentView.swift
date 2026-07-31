import SwiftUI
import AppKit
import DjayBridge

/// 2026-07-27, "one-panel-per-deck" variant: this now renders ONE deck
/// (`deckNumber` picks deck 1 or 2's slice of `AppState`'s per-deck
/// published properties) instead of both decks stacked in one panel —
/// `main.swift` instantiates this view twice, once per independent
/// `NSPanel`, each positioned above its own deck in djay Pro (see
/// `Accessibility.swift`'s `getDeckScreenFrame`). Published as its own new
/// release alongside the combined two-deck banner, not replacing it — see
/// DeckPhraseView.swift's header comment.
///
/// Layout/clipping fixes below carried over unchanged from the combined
/// version (still apply per-panel): a bounded-width `ScrollView(.vertical)`
/// so `ViewThatFits` measures real width, a shape-drawn (not clipped)
/// rounded background so hover tooltips aren't cut off, and auto-fit
/// height via `ContentHeightKey` so a deck that wraps onto a second line
/// doesn't get silently cut off at the bottom.
///
/// 2026-07-28: briefly tried making the panel HUG its content's natural
/// width instead of stretching to fill the window (a `ContentWidthKey`
/// mirroring `ContentHeightKey` below, plus a live width auto-fit in
/// main.swift) — reverted the same day after it turned out to have a
/// genuine infinite-growth bug (a `Spacer` inside `DeckPhraseView` made
/// the width MEASUREMENT self-referential with the width it was fed —
/// see CLAUDE.md for the full diagnosis) that a follow-up fix attempt
/// still didn't fully resolve. Back to filling `geo.size.width` — the
/// panel's default width is set once at launch (`main.swift`'s
/// `panelWidth(forDeck:)`) and otherwise left to manual dragging/
/// resizing, which is fully free (`PhraseCounterPanel.constrainFrameRect`).
private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ContentView: View {
    @EnvironmentObject var appState: AppState
    let deckNumber: Int

    /// Reserved on the trailing edge of the content so the 16/32 picker
    /// never sits directly under the resize handle (bottom-trailing).
    private let controlReserve: CGFloat = 30
    /// Reserved on the LEADING edge (2026-07-28) — the close button moved
    /// to top-leading this session (see the `.overlay(alignment:
    /// .topLeading)` below) to stop it overlapping the resize handle at
    /// bottom-trailing, but with the panel now hugging its content's
    /// natural width instead of always stretching to fill the window (see
    /// this file's header comment), that left it sitting right on top of
    /// the deck-number label ("D1"/"D2") instead — confirmed directly by
    /// the user. Smaller than `controlReserve`: this only needs to clear
    /// one small circular button, not a button plus a separate resize grip.
    private let controlReserveLeading: CGFloat = 22

    private var info: DeckInfo { deckNumber == 1 ? appState.deck1Info : appState.deck2Info }
    // Named `playPosition`, not `position` — `View` already declares a
    // `position(_:)` modifier, and Swift's overload resolution picked that
    // curried method instead of this computed property when they shared a
    // name, producing a confusing "cannot convert (CGPoint) -> some View"
    // build error at the call site below.
    private var playPosition: PhraseClock.Position? { deckNumber == 1 ? appState.deck1Position : appState.deck2Position }
    private var calibrationSource: String? { deckNumber == 1 ? appState.deck1CalibrationSource : appState.deck2CalibrationSource }
    private var structureInfo: DjayStructureInfo? { deckNumber == 1 ? appState.deck1StructureInfo : appState.deck2StructureInfo }
    private var currentSection: StructureBar.Section? { deckNumber == 1 ? appState.deck1CurrentSection : appState.deck2CurrentSection }
    private var upcomingCue: AppState.UpcomingCue? { deckNumber == 1 ? appState.deck1UpcomingCue : appState.deck2UpcomingCue }
    private var nextPhraseBar: Int? { deckNumber == 1 ? appState.deck1NextPhraseBar : appState.deck2NextPhraseBar }
    private var elapsed: Double? { deckNumber == 1 ? appState.deck1Elapsed : appState.deck2Elapsed }
    private var pressPlayIn: AppState.PressPlayHint? { deckNumber == 1 ? appState.deck1PressPlayIn : appState.deck2PressPlayIn }
    private var beatsPerPhraseBinding: Binding<Int> {
        deckNumber == 1 ? $appState.deck1BeatsPerPhrase : $appState.deck2BeatsPerPhrase
    }

    var body: some View {
        GeometryReader { geo in
            let widthScale = geo.size.width / Tokens.baselineBannerWidth
            let heightScale = geo.size.height / Tokens.baselineBannerHeight
            let scale = min(Tokens.maxScale, max(Tokens.minScale, min(widthScale, heightScale)))

            ScrollView(.vertical, showsIndicators: false) {
                DeckPhraseView(
                    scale: scale,
                    deckNumber: deckNumber,
                    info: info,
                    position: playPosition,
                    calibrationSource: calibrationSource,
                    structureInfo: structureInfo,
                    currentSection: currentSection,
                    upcomingCue: upcomingCue,
                    nextPhraseBar: nextPhraseBar,
                    elapsed: elapsed,
                    pressPlayIn: pressPlayIn,
                    dataAccessStatus: appState.dataAccessStatus,
                    beatsPerPhrase: beatsPerPhraseBinding
                )
                .padding(.leading, controlReserveLeading * scale)
                .padding(.trailing, controlReserve * scale)
                .frame(width: geo.size.width, alignment: .top)
                .background(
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
                    RoundedRectangle(cornerRadius: 10 * scale)
                        .strokeBorder(Tokens.stroke, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.5), radius: 8 * scale, y: 2 * scale)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onPreferenceChange(ContentHeightKey.self) { height in
                if deckNumber == 1 { appState.desiredContentHeight1 = Double(height) }
                else { appState.desiredContentHeight2 = Double(height) }
            }
            .overlayPreferenceValue(HoverTipPreferenceKey.self) { request in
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
            .overlay(alignment: .topLeading) {
                // Each panel is a borderless NSPanel (deliberate — no title
                // bar for a HUD), so it has no native close button either.
                // Closing either deck's panel quits the whole app — this is
                // a single-process tool, not two independent programs.
                //
                // Top-LEADING, not top-trailing (2026-07-28) — with the
                // panel now hugging its content's natural width instead of
                // always stretching to fill the window (see this file's
                // header comment), a short single-line row left the close
                // button's top-right corner and the resize handle's
                // bottom-right corner close enough together to visually
                // overlap. Opposite corners entirely removes the
                // possibility, regardless of how short/narrow the panel
                // ends up.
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
