import SwiftUI
import DjayBridge

/// 2026-07-27: the suggested-exit and auto-detected-change secondary items
/// were dropped from this view, and ContentView.swift/main.swift moved
/// from one shared panel to one independent NSPanel per deck, positioned
/// above that deck in djay Pro — a direct answer to Jay_Dizzle's forum
/// #18 feedback ("only interested in the beats/bars to next cue point and
/// the phrase... separate window per deck"). Published as its own new
/// release (not overwriting the previous combined-banner one) — same
/// preserve-both approach as v1.0.0/v1.1.0: the older release's README
/// and tag stay exactly as they were, with a note+link added pointing
/// forward, and this one links back.
///
/// Compact horizontal banner strip for one deck — replaced the tall
/// vertical block (2026-07-24) after three separate people on the
/// Algoriddim community thread reported the previous layout "blocks a lot
/// of djay Pro screen" and asked for a landscape/banner shape instead
/// (community.algoriddim.com/t/phrase-analysis-tool-energy-cue-countdowns/42806).
/// Jay_Dizzle specifically named phrase countdown + phrase analysis as the
/// only essential info for their workflow — everything else here is kept
/// but demoted to smaller secondary items rather than removed outright,
/// except the waveform/timeline views (RhythmWaveView, StructureTimelineView)
/// and the energy scale, which are dropped entirely: at banner height they
/// have no room to be legible, and no one asked to keep them specifically.
/// A full copy of the previous version (with waveforms) is kept at
/// ~/djay-phrase-tool/djay-pro-bridge-original-avec-waveforms.
///
/// Refined 2026-07-24 (same day, after seeing it live): merged from two
/// stacked rows into a single row per deck, `identityCluster`/
/// `liveNumbersCluster` always fully shown, secondary countdowns demoted.
///
/// Refined again 2026-07-25 (real-condition screenshots showed the first
/// version of that responsive row was still broken): the secondary
/// countdowns weren't shrinking gracefully as the window narrowed, they
/// were getting cut off MID-STRING ("sortie 352.6s (M19" — closing paren
/// and last digit just gone). Root cause: they'd overflowed the panel's
/// own width and were being clipped by the enclosing `ScrollView`'s
/// horizontal scroll range, which has no visible scrollbar on this
/// borderless HUD — so it read as broken/missing info, not "scroll to see
/// it." `secondaryCluster` is now a `ViewThatFits` over a fixed sequence of
/// COMPLETE variants (all four items → drop the sync hint → drop the
/// auto-detected transition → cue only → nothing) — each variant is either
/// fully visible or not shown at all, never sliced partway through.
///
/// Refined a third time 2026-07-25 (real-condition screenshots again — this
/// time GROWING the window's HEIGHT, not shrinking width): `scale` is
/// `min(widthScale, heightScale)`, so a window that gets much taller than
/// it is wide drives `scale` (and every font size) up disproportionately —
/// each glyph gets bigger while the width available for secondary content
/// grows much more slowly, so items got dropped even though the window as
/// a whole was getting BIGGER, not smaller. Two fixes:
/// 1. Found a second, subtler instance of the same "fake fit" bug as the
///    ScrollView issue above: `Text` with `.lineLimit(1)` truncates itself
///    (draws "…") to fit almost ANY given width rather than reporting that
///    it doesn't fit — so `ViewThatFits` saw the smallest single-item
///    variant as always "fitting" and stopped there, even when that item
///    could only render truncated ("sortie 12…"). Every item Text now
///    carries `.fixedSize(horizontal: true, ...)` so it reports its TRUE
///    ideal width, and `ViewThatFits` can honestly reject it.
/// 2. Added a second axis of adaptation on top of the item-dropping one,
///    per the user's own suggestion: when the full one-line layout
///    (identity + numbers + ALL secondary items + picker) doesn't fit,
///    wrap the secondary items onto their OWN second line underneath the
///    main row, instead of only ever shrinking that content away. `body`
///    now picks between `oneLineFull` and `twoLineVariant` — the exact
///    same secondary-item content, just reflowed rather than trimmed
///    first.
struct DeckPhraseView: View {
    let scale: CGFloat
    let deckNumber: Int
    let info: DeckInfo
    let position: PhraseClock.Position?
    let calibrationSource: String?
    let structureInfo: DjayStructureInfo?
    let currentSection: StructureBar.Section?
    let upcomingCue: AppState.UpcomingCue?
    let nextPhraseBar: Int?
    let elapsed: Double?
    let pressPlayIn: AppState.PressPlayHint?
    let dataAccessStatus: DjayLibraryLookup.DataAccessStatus
    @Binding var beatsPerPhrase: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sectionLabel: String {
        switch currentSection {
        case .intro: return L.t("INTRO", "INTRO")
        case .groove: return L.t("GROOVE", "GROOVE")
        case .breakSection: return L.t("BREAK", "BREAK")
        case .drop: return L.t("DROP", "DROP")
        case .outro: return L.t("OUTRO", "OUTRO")
        case nil: return ""
        }
    }

    private var sectionColor: Color {
        switch currentSection {
        case .intro, .outro, nil: return Tokens.textSecondary
        case .groove: return Tokens.accent
        case .breakSection: return Tokens.breakOrExit
        case .drop: return Tokens.drop
        }
    }

    // Tightened 2026-07-24 (user request: "des phrases plus courtes et
    // parlantes" — impeccable's `clarify` playbook: say the one fact that
    // matters, drop restated context) — every tooltip in this file was
    // previously a full sentence explaining the mechanism; now each just
    // names the state/value and the one signal that identifies it.
    private var sectionHelp: String {
        switch currentSection {
        case .intro: return L.t("Intro — énergie faible", "Intro — low energy")
        case .groove: return L.t("Groove — état normal", "Groove — normal state")
        case .breakSection: return L.t("Break — kick absent", "Break — kick dropped out")
        case .drop: return L.t("Drop — kick de retour", "Drop — kick back")
        case .outro: return L.t("Outro — énergie en baisse", "Outro — energy tapering off")
        case nil: return ""
        }
    }

    /// Local vs. streaming vs. manual, restored 2026-07-24 (it existed as
    /// inline text before the banner rewrite, got silently dropped) — as a
    /// small icon with the full detail on hover instead, since a banner has
    /// no room for "auto (apple-music, 127.0 BPM)" spelled out inline.
    ///
    /// Extended 2026-07-25: manual calibration (⌃⌥1/⌃⌥2) used to fall
    /// through to `nil` here (no icon at all) — reported as "logo local ou
    /// streaming manquant sur D2." That deck's track had actually been
    /// calibrated manually (in a past session, remembered by
    /// artist+title), so showing NOTHING wasn't "no info by design," it
    /// just looked broken/inconsistent next to a deck that does show an
    /// icon. Manual calibration now gets its own icon too, so a calibrated
    /// deck always shows *some* status icon.
    private var sourceIcon: String? {
        guard let calibrationSource else { return nil }
        if calibrationSource.contains("local") { return "internaldrive" }
        if calibrationSource.contains("apple-music") || calibrationSource.contains("spotify") || calibrationSource.contains("soundcloud") {
            return "icloud"
        }
        if calibrationSource.contains("manuel") || calibrationSource.contains("manual") {
            return "hand.tap"
        }
        return nil
    }

    /// Live beat duration (content-seconds, same space as `elapsed` and
    /// every countdown's `secondsUntil`) — from the deck's own displayed
    /// BPM/BPM%, not `structureInfo.bpm` (djay's static analysis), so it
    /// tracks a pitch-bent deck correctly.
    private var beatDuration: Double? {
        guard let bpm = PhraseClock.parseBPM(info.bpm) else { return nil }
        let percent = PhraseClock.parsePercent(info.bpmPercent)
        let effective = PhraseClock.effectiveBPM(rawBPM: bpm, bpmPercent: percent)
        guard effective > 0 else { return nil }
        return 60.0 / effective
    }

    /// Guarded against a real crash (2026-07-25, confirmed via the actual
    /// macOS crash report — "opens then closes immediately" with no error
    /// shown): `Int(...)` traps at runtime if the Double it's converting
    /// doesn't fit in Int's range. `secondsUntil` can legitimately be huge
    /// (e.g. a track with no cue point after the current position — the
    /// "next cue" lookup falling back to a large/sentinel duration) or
    /// non-finite; dividing that by a small `beatDuration` easily overflows
    /// `Int.max`. Bug predates this session's layout work — it just hadn't
    /// been hit by a real `secondsUntil` value until now.
    private func beatsSuffix(_ secondsUntil: Double) -> String {
        guard let beatDuration, beatDuration > 0 else { return "" }
        let beatsDouble = (secondsUntil / beatDuration).rounded()
        guard beatsDouble.isFinite, abs(beatsDouble) < Double(Int.max) else { return "" }
        let beats = Int(beatsDouble)
        return L.t(" · \(beats)t", " · \(beats)b")
    }

    /// Fixed-width seconds format (2026-07-24: "le décompte des secondes...
    /// fait osciller toute la ligne") — the root cause: a value crossing
    /// the 10s mark changes digit COUNT ("9.8s" → "10.1s"), and
    /// `.monospacedDigit()` alone only guarantees each digit is the same
    /// width, not that the string has the same digit count. Padding to a
    /// fixed integer width (`%4.1f`) keeps the rendered string the same
    /// length across that crossing, so nothing after it has to shift.
    private func fixedSeconds(_ value: Double) -> String {
        String(format: "%4.1fs", value)
    }

    private func f(_ base: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        Tokens.font(base, scale: scale, weight: weight, design: design)
    }

    private func s(_ base: CGFloat) -> CGFloat {
        Tokens.space(base, scale: scale)
    }

    /// Whether there's anything at all to show beyond identity + live
    /// numbers — used to skip the divider/secondary cluster entirely
    /// rather than reserve empty space.
    private var hasSecondaryContent: Bool {
        pressPlayIn != nil || upcomingCue != nil
    }

    var body: some View {
        Group {
            if position != nil, hasSecondaryContent {
                // Two full-row candidates, not a single row that merely
                // compresses (2026-07-25) — see the header comment's point
                // 2. `oneLineFull` is measured HONESTLY (every item
                // `.fixedSize`, nothing self-truncating) so `ViewThatFits`
                // can correctly reject it once it doesn't actually fit;
                // `twoLineVariant` then gets the secondary items their own
                // full-width line, with the existing item-dropping
                // `ViewThatFits` as a last-resort fallback if even a full
                // second line isn't wide enough.
                ViewThatFits(in: .horizontal) {
                    oneLineFull
                    twoLineVariant
                }
            } else {
                mainRow
            }
        }
        .padding(.horizontal, s(Tokens.Space.md))
        .padding(.vertical, s(Tokens.Space.sm))
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Tokens.textPrimary)
        .background(position?.isInAlertWindow == true ? Tokens.alert.opacity(0.25) : Color.clear)
        .cornerRadius(8 * scale)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: position?.isInAlertWindow)
    }

    /// Identity + live numbers + picker — no secondary content. This is
    /// the whole row when there's nothing secondary to show, and the
    /// shared first line of `oneLineFull`/`twoLineVariant` otherwise.
    private var mainRow: some View {
        HStack(alignment: .center, spacing: 0) {
            identityCluster
                .frame(minWidth: 140 * scale, alignment: .leading)
                .layoutPriority(2)

            divider(height: 26)

            liveNumbersCluster
                .layoutPriority(2)

            Spacer(minLength: s(Tokens.Space.xs))

            picker
        }
    }

    private var picker: some View {
        Picker("", selection: $beatsPerPhrase) {
            Text("16").tag(16)
            Text("32").tag(32)
        }
        .pickerStyle(.segmented)
        .frame(width: 70 * scale)
        .labelsHidden()
        .controlSize(.mini)
        .layoutPriority(1)
        .hoverTip(L.t("Longueur de phrase (16 ou 32 temps)", "Phrase length (16 or 32 beats)"), scale: scale)
    }

    /// Everything on one line: `mainRow` plus ALL secondary items, none
    /// dropped. `.fixedSize` on the secondary block makes this an honest
    /// candidate for `ViewThatFits` — it reports its true full width
    /// instead of quietly truncating itself to claim it fits.
    private var oneLineFull: some View {
        HStack(alignment: .center, spacing: 0) {
            identityCluster
                .frame(minWidth: 140 * scale, alignment: .leading)
                .layoutPriority(2)

            divider(height: 26)

            liveNumbersCluster
                .layoutPriority(2)

            HStack(spacing: 0) {
                divider(height: 20)
                fullSecondaryContent
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: s(Tokens.Space.xs))

            picker
        }
    }

    /// `mainRow` on top, secondary items reflowed onto their own line
    /// underneath (2026-07-25, user request: let content wrap to a second
    /// line on resize rather than only ever shrinking/dropping it) —
    /// tried only once `oneLineFull` has been measured and rejected. The
    /// second line keeps a small leading indent to read as a detail of the
    /// row above it, and still degrades item-by-item via the existing
    /// prefix `ViewThatFits` if even a full-width second line isn't enough
    /// (e.g. a genuinely tiny window).
    private var twoLineVariant: some View {
        VStack(alignment: .leading, spacing: s(3)) {
            mainRow
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(stride(from: availableSecondaryItems.count, through: 0, by: -1)), id: \.self) { count in
                        secondaryBlock(items: Set(availableSecondaryItems.prefix(count)), showDivider: false)
                    }
                }
            }
            .padding(.leading, s(Tokens.Space.lg))
        }
    }

    private func divider(height: CGFloat) -> some View {
        Rectangle()
            .fill(Tokens.textSecondary.opacity(0.15))
            .frame(width: 1, height: height * scale)
            .padding(.horizontal, s(Tokens.Space.sm))
    }

    /// Deck number, source, title, artist — "what's loaded and where it
    /// came from." Grouped as its own block, always shown in full: this
    /// and `liveNumbersCluster` are the two things a DJ actually needs at a
    /// glance, so they never compress even when the window gets tight.
    private var identityCluster: some View {
        HStack(alignment: .center, spacing: s(5)) {
            Text("D\(deckNumber)")
                .font(f(Tokens.TypeSize.headline, weight: .bold))
                .foregroundStyle(Tokens.textSecondary)
                .hoverTip(L.t("Platine \(deckNumber)", "Deck \(deckNumber)"), scale: scale)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: s(4)) {
                    if let sourceIcon {
                        Image(systemName: sourceIcon)
                            .font(f(Tokens.TypeSize.micro))
                            .foregroundStyle(Tokens.textSecondary)
                            .hoverTip(calibrationSource ?? "", scale: scale)
                    }
                    Text(info.title ?? "—")
                        .font(f(Tokens.TypeSize.caption, weight: .medium))
                        .lineLimit(1)
                }
                if let artist = info.artist {
                    Text(artist)
                        .font(f(Tokens.TypeSize.micro))
                        .foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1)
                }
            }
            .hoverTip(calibrationSource ?? L.t("Pas encore calibré", "Not calibrated yet"), scale: scale)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    /// Phrase number, bar/beat position, countdown, section badge — "where
    /// we are right now and what's coming." Always shown in full, same
    /// reasoning as `identityCluster`.
    @ViewBuilder
    private var liveNumbersCluster: some View {
        if let p = position {
            HStack(alignment: .firstTextBaseline, spacing: s(Tokens.Space.sm)) {
                Text("\(p.phraseNumber)")
                    // Ratio lowered 0.62 → 0.5 (2026-07-25, "réduire un peu
                    // la taille du numéro de phrase") — multiplies the same
                    // `scale` factor as everything else in the row, so this
                    // shrinks it consistently whether the window was
                    // resized narrower or shorter, not just one axis.
                    .font(f(Tokens.TypeSize.hero * 0.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Tokens.accent)
                    .monospacedDigit()
                    .frame(minWidth: 34 * scale, alignment: .trailing)
                    .hoverTip(L.t("Numéro de phrase", "Phrase number"), scale: scale)

                Text(L.t(
                    "M\(p.barInPhrase)/\(beatsPerPhrase / 4)·T\(p.beatInBar)",
                    "B\(p.barInPhrase)/\(beatsPerPhrase / 4)·b\(p.beatInBar)"
                ))
                    .font(f(Tokens.TypeSize.body, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Tokens.textSecondary)
                    .hoverTip(L.t(
                        "Mesure \(p.barInPhrase)/\(beatsPerPhrase / 4). temps \(p.beatInBar)",
                        "Bar \(p.barInPhrase)/\(beatsPerPhrase / 4). beat \(p.beatInBar)"
                    ), scale: scale)

                // Bar number leads (2026-07-24 request: "simpler to follow
                // than seconds, but keep the seconds too") — same "Mxxx"
                // convention as the cue/exit/transition countdowns, seconds
                // kept right after as the precise backup. Falls back to the
                // old beats·seconds reading when no structureInfo is
                // available yet for this track (no bar number possible
                // without it).
                Group {
                    if let nextPhraseBar {
                        Text("↓ M\(nextPhraseBar)·\(fixedSeconds(p.secondsUntilNextPhrase))")
                    } else {
                        Text("↓ \(p.beatsUntilNextPhrase)·\(fixedSeconds(p.secondsUntilNextPhrase))")
                    }
                }
                    .font(f(Tokens.TypeSize.headline, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(p.isInAlertWindow ? Tokens.alert : Tokens.textPrimary)
                    .hoverTip(L.t(
                        "Prochaine Phrase\(nextPhraseBar != nil ? " — mesure \(nextPhraseBar!)" : "")",
                        "Next Phrase\(nextPhraseBar != nil ? " — bar \(nextPhraseBar!)" : "")"
                    ), scale: scale)

                if !sectionLabel.isEmpty {
                    Text(sectionLabel)
                        .font(f(Tokens.TypeSize.micro, weight: .bold))
                        .foregroundStyle(sectionColor)
                        .padding(.horizontal, s(5))
                        .padding(.vertical, s(2))
                        .background(sectionColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4 * scale))
                        .hoverTip(sectionHelp, scale: scale)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        } else if dataAccessStatus != .ok {
            // Added 2026-07-31 for a real, confirmed report (Algoriddim
            // forum, "skymakai"): without this branch, a denied "access
            // data from other apps" permission (macOS App Data protection
            // — a DIFFERENT permission from Accessibility) looked
            // IDENTICAL to a track djay just hasn't analyzed yet — both
            // silently sat on "Searching djay's database…" forever, with
            // no way for the user (or us, remotely) to tell which one it
            // was. See `DjayLibraryLookup.checkDataAccess`'s doc comment.
            HStack(spacing: s(6)) {
                Text(dataAccessStatus == .permissionDenied
                    ? L.t("Accès aux données djay refusé", "Access to djay's data denied")
                    : L.t("Données djay introuvables", "djay's data not found"))
                    .font(f(Tokens.TypeSize.caption, weight: .semibold))
                    .foregroundStyle(Tokens.alert)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .hoverTip(dataAccessStatus == .permissionDenied
                ? L.t(
                    "macOS a refusé l'accès aux données de djay (permission « accès aux données d'autres apps », différente de l'Accessibilité). Dans Terminal : tccutil reset SystemPolicyAppData com.yanchau.djay-phrase-tool puis relancer l'app.",
                    "macOS denied access to djay's own data (the \"access data from other apps\" permission — different from Accessibility). In Terminal: tccutil reset SystemPolicyAppData com.yanchau.djay-phrase-tool then relaunch the app."
                )
                : L.t(
                    "Le dossier de données de djay est introuvable à l'emplacement attendu — djay est-il installé et a-t-il déjà analysé au moins une track ?",
                    "djay's data folder wasn't found where expected — is djay installed, and has it analyzed at least one track?"
                ), scale: scale)
        } else if elapsed == nil {
            Text(L.t("Temps de lecture indisponible", "Track time unavailable"))
                .font(f(Tokens.TypeSize.caption, weight: .semibold))
                .foregroundStyle(Tokens.alert)
                .fixedSize(horizontal: true, vertical: false)
                .hoverTip(L.t(
                    "Affiche le temps écoulé ou restant dans djay, puis replie le navigateur de bibliothèque si nécessaire.",
                    "Show elapsed or remaining time in djay, then collapse the library browser if needed."
                ), scale: scale)
        } else {
            HStack(spacing: s(6)) {
                Text(L.t("Recherche dans la base djay…", "Searching djay's database…"))
                    .font(f(Tokens.TypeSize.caption))
                    .foregroundStyle(Tokens.textSecondary)
                Text(L.t("(⌃⌥\(deckNumber) sur le kick)", "(⌃⌥\(deckNumber) on the kick)"))
                    .font(f(Tokens.TypeSize.micro))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .hoverTip(L.t(
                "Pas encore analysé — ⌃⌥\(deckNumber) sur le kick pour calibrer",
                "Not analyzed yet — ⌃⌥\(deckNumber) on the kick to calibrate"
            ), scale: scale)
        }
    }

    /// One item in the secondary cluster — kept as an enum (rather than
    /// composing `Optional` views ad hoc) so `ViewThatFits` variants below
    /// can be expressed as plain sets, easy to read as a priority order.
    ///
    /// `.exit`/`.transition` (suggested mix-out point, auto-detected
    /// structural change) removed 2026-07-27 — Algoriddim forum thread
    /// #18, Jay_Dizzle after real-condition use: "I'm only interested in
    /// the beats/bars to next cue point and the phrase" — kept as their
    /// own separate variant rather than replacing v1.1.0 in place (see
    /// this file's own AppState/README/forum notes on that decision).
    private enum SecondaryItem: Hashable {
        case pressPlay, cue
    }

    /// Only the items that actually have data for THIS deck right now, in
    /// descending priority order — the DJ's own cue point (ground truth)
    /// first, then the press-play sync hint (only present when this deck
    /// is paused, but directly actionable when it is). `ViewThatFits` in
    /// `body` tries decreasing-length PREFIXES of this exact list.
    ///
    /// Building variants this way (2026-07-25), instead of a fixed list of
    /// static item-sets, fixes a real bug: a static set like `[.cue,
    /// .pressPlay]` renders `EmptyView()` whenever THIS deck has neither —
    /// and `ViewThatFits` picks the first variant that FITS — an empty
    /// view always fits — so it would stop there and silently hide a
    /// later variant that had real content. Prefixes of the
    /// actually-available list can only be empty at the very end, once
    /// everything has already been offered.
    private var availableSecondaryItems: [SecondaryItem] {
        var items: [SecondaryItem] = []
        if upcomingCue != nil { items.append(.cue) }
        if pressPlayIn != nil { items.append(.pressPlay) }
        return items
    }

    /// ALL currently-available secondary items in one group — used only by
    /// `oneLineFull`, which needs an honest "everything, at true size"
    /// candidate for `ViewThatFits` to measure. `.fixedSize` (2026-07-25)
    /// is what makes that honesty possible: without it, the inner `Text`s'
    /// `.lineLimit(1)` truncation makes them silently report "fits" at
    /// almost any width, which is the same class of bug the ScrollView fix
    /// above solved for the panel as a whole — see the header comment.
    private var fullSecondaryContent: some View {
        HStack(spacing: s(Tokens.Space.sm)) {
            if let pressPlayIn { pressPlayView(pressPlayIn) }
            if let upcomingCue { cueView(upcomingCue) }
        }
        .font(f(Tokens.TypeSize.micro))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// A single COMPLETE secondary-cluster rendering for a given subset of
    /// items — never a partial/truncated one. Each variant `ViewThatFits`
    /// tries (see `twoLineVariant`) either shows in full or is skipped
    /// entirely in favor of a smaller one — no partway-through clipping.
    /// `.fixedSize` on the inner group (2026-07-25) is the same fix as
    /// `fullSecondaryContent`'s: without it, `Text.lineLimit(1)`
    /// self-truncates to claim it fits any width, which defeats
    /// `ViewThatFits`'s ability to reject an item that doesn't actually
    /// fit in favor of a shorter prefix.
    @ViewBuilder
    private func secondaryBlock(items: Set<SecondaryItem>, showDivider: Bool = true) -> some View {
        let hasAny = (items.contains(.pressPlay) && pressPlayIn != nil)
            || (items.contains(.cue) && upcomingCue != nil)
        if !hasAny {
            EmptyView()
        } else {
            HStack(spacing: 0) {
                if showDivider {
                    divider(height: 20)
                }
                HStack(spacing: s(Tokens.Space.sm)) {
                    if items.contains(.pressPlay), let pressPlayIn {
                        pressPlayView(pressPlayIn)
                    }
                    if items.contains(.cue), let upcomingCue {
                        cueView(upcomingCue)
                    }
                }
                .font(f(Tokens.TypeSize.micro))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func pressPlayView(_ hint: AppState.PressPlayHint) -> some View {
        let playingBar = hint.barNumber.map { "\($0)" } ?? "?"
        let pausedBar = hint.pausedBarNumber.map { "\($0)" } ?? "?"
        return Text(L.t(
            "▶ D\(hint.playingDeckNumber)·M\(playingBar) (\(fixedSeconds(hint.secondsUntil)))→D\(deckNumber)·M\(pausedBar)",
            "▶ D\(hint.playingDeckNumber)·b\(playingBar) (\(fixedSeconds(hint.secondsUntil)))→D\(deckNumber)·b\(pausedBar)"
        ))
            // Bigger than the other secondary items (2026-07-27 request:
            // "augmenter la taille de la police du calage jaune") — set
            // directly on this Text rather than on the shared HStack
            // (fullSecondaryContent/secondaryBlock), which would also
            // have grown the cue countdown next to it. A closer `.font`
            // wins over the ancestor's, so only this one item grows.
            // `.fixedSize`/`ViewThatFits` upstream still measure this
            // honestly at its real (now bigger) width, so it still
            // degrades to the item-dropping/2-line fallback rather than
            // silently overflowing if a given window is too narrow for it.
            .font(f(Tokens.TypeSize.caption, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Tokens.pressPlay)
            .hoverTip(L.t(
                "Lance dans \(fixedSeconds(hint.secondsUntil)) pour être en phase (repère : mesure \(playingBar))",
                "Press play in \(fixedSeconds(hint.secondsUntil)) to land in phase (landmark: bar \(playingBar))"
            ), scale: scale)
    }

    private func cueView(_ cue: AppState.UpcomingCue) -> some View {
        let barSuffix = cue.barNumber.map { " (M\($0))" } ?? ""
        return HStack(spacing: s(3)) {
            RoundedRectangle(cornerRadius: 2 * scale)
                .fill(Tokens.cue)
                .frame(width: 8 * scale, height: 8 * scale)
            Text("\(fixedSeconds(cue.secondsUntil))\(barSuffix)\(beatsSuffix(cue.secondsUntil))")
                .monospacedDigit()
        }
        // Bigger than the shared `.micro` secondary-row size, same
        // treatment as `pressPlayView` (2026-07-28 request) — the DJ's own
        // cue point is ground truth, worth reading at a glance like the
        // sync hint next to it.
        .font(f(Tokens.TypeSize.caption, weight: .semibold))
        .foregroundStyle(Tokens.cue)
        .hoverTip(L.t(
            "Cue point suivant",
            "Next cue point"
        ), scale: scale)
    }

}
