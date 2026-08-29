import Foundation
import DjayBridge
import Combine



/// Threading: the background queue's only job is calling the (blocking)
/// Accessibility C API off the main thread and handing back plain value
/// types. Every mutation of TimeInterpolator/PlayStateDebouncer/PhraseClock/
/// DownbeatOffsetStore happens exclusively on the main thread — both from
/// the ~8fps AX-poll callback and a separate ~60Hz render Timer (which only
/// reads). Single-threaded confinement needs no lock, unlike Reader's
/// SharedState+NSLock.
final class AppState: ObservableObject {
    @Published var deck1Info = DeckInfo()
    @Published var deck2Info = DeckInfo()
    @Published var deck1Position: PhraseClock.Position?
    @Published var deck2Position: PhraseClock.Position?
    /// Absolute bar number at which the NEXT phrase boundary lands — same
    /// real-beat-counting method (`barNumber(at:info:)`) already used for
    /// cue/exit/transition countdowns, applied to the phrase countdown too
    /// (2026-07-24, user request: "simpler to follow than counting seconds,
    /// but keep the seconds too"). Nil whenever `structureInfo` isn't
    /// available yet for this track — the seconds/beats countdown still
    /// works without it, this is a bonus when the data exists.
    @Published var deck1NextPhraseBar: Int?
    @Published var deck2NextPhraseBar: Int?
    /// Precise elapsed time, exposed only for the Volet 3 structure timeline's
    /// position marker (PhraseClock.Position already carries the beat/phrase
    /// breakdown other views need).
    @Published var deck1Elapsed: Double?
    @Published var deck2Elapsed: Double?
    /// Human-readable origin of the current downbeat calibration, for display
    /// only (e.g. "manuel", "auto (apple-music, 127.0 BPM)"). Nil = uncalibrated.
    @Published var deck1CalibrationSource: String?
    @Published var deck2CalibrationSource: String?
    /// Whether djay's own analysis cache is actually readable — see
    /// `DjayLibraryLookup.checkDataAccess`'s doc comment. Global, not
    /// per-deck (it's one directory, not one per deck); re-checked
    /// whenever a lookup comes back empty so it can recover mid-session if
    /// the user grants the permission after already launching.
    @Published var dataAccessStatus: DjayLibraryLookup.DataAccessStatus = .ok

    /// Each deck's own true intrinsic content height, as measured by
    /// `ContentView`'s `ContentHeightKey` (2026-07-25) — read by
    /// `main.swift` to grow that deck's actual `NSPanel` when it wraps
    /// onto a second line and needs more room than the window currently
    /// has. See `ContentView`'s header comment for why this exists instead
    /// of relying on scrolling alone. Split into one value per deck
    /// 2026-07-27 alongside the move to one independent panel per deck —
    /// each panel now only needs to grow for its OWN content, not the
    /// combined height of both decks.
    @Published var desiredContentHeight1: Double?
    @Published var desiredContentHeight2: Double?

    /// Volet 3: structure analysis from djay's cached waveform (see
    /// DjayBridge/DjayLibraryLookup.swift). Independent of downbeat
    /// calibration — fetched for every track regardless of which
    /// calibration path applies.
    @Published var deck1StructureInfo: DjayStructureInfo?
    @Published var deck2StructureInfo: DjayStructureInfo?
    @Published var deck1CurrentSection: StructureBar.Section?
    @Published var deck2CurrentSection: StructureBar.Section?
    /// The DJ's own cue points (ground truth) and the countdown/bar-number
    /// to the next one.
    @Published var deck1CuePoints: [Double] = []
    @Published var deck2CuePoints: [Double] = []
    @Published var deck1UpcomingCue: UpcomingCue?
    @Published var deck2UpcomingCue: UpcomingCue?

    struct UpcomingCue {
        let secondsUntil: Double
        let barNumber: Int?
    }
    /// Current phrase's energy level, 1-10 (Mixed In Key-style scale).
    @Published var deck1EnergyLevel: Int?
    @Published var deck2EnergyLevel: Int?

    /// Shown on a PAUSED deck: seconds until the OTHER (playing) deck's
    /// next phrase boundary — press play on this deck now-plus-that-long
    /// to land in phrase, assuming this deck's cue point sits on its own
    /// downbeat (standard DJ practice, not verified per-track). Also the
    /// PLAYING deck's own bar number at that future moment — added
    /// 2026-07-20 at the user's request ("le numéro de barre sur lequel
    /// il faut lancer" instead of just a countdown), since a DJ watching
    /// the playing deck's own bar count go by can time the launch off
    /// that number directly rather than doing mental countdown math.
    struct PressPlayHint {
        let secondsUntil: Double
        let barNumber: Int?
        /// Which deck `barNumber` belongs to (the PLAYING one, not the
        /// paused deck this hint is shown on) — added 2026-07-20 so the
        /// text can say "mesure N du deck X" instead of a bare, ambiguous
        /// "mesure N" that didn't say whose bar count it was.
        let playingDeckNumber: Int
        /// The PAUSED deck's own bar number — the one this hint is shown
        /// on. Static while paused (it's wherever its cue point sits, not
        /// a moving position), but the user asked for both decks' bar
        /// numbers named side by side ("de chaque deck"), not just the
        /// playing one — a single labeled number wasn't what was asked.
        let pausedBarNumber: Int?
    }
    @Published var deck1PressPlayIn: PressPlayHint?
    @Published var deck2PressPlayIn: PressPlayHint?

    @Published var deck1BeatsPerPhrase: Int = 32 {
        didSet {
            guard deck1BeatsPerPhrase != oldValue else { return }
            phraseClock1.beatsPerPhrase = deck1BeatsPerPhrase
            persistPref(deck: 1)
        }
    }
    @Published var deck2BeatsPerPhrase: Int = 32 {
        didSet {
            guard deck2BeatsPerPhrase != oldValue else { return }
            phraseClock2.beatsPerPhrase = deck2BeatsPerPhrase
            persistPref(deck: 2)
        }
    }

    private let djay: DjayApp
    private var interp1 = TimeInterpolator()
    private var interp2 = TimeInterpolator()
    private var playDebounce1 = PlayStateDebouncer()
    private var playDebounce2 = PlayStateDebouncer()
    private var phraseClock1 = PhraseClock()
    private var phraseClock2 = PhraseClock()
    private var previousTitle1: String?
    private var previousArtist1: String?
    private var previousTitle2: String?
    private var previousArtist2: String?
    /// Last successfully-read (bpm, bpmPercent) pair per deck. djay's
    /// Accessibility tree is view-dependent (e.g. expanding the library
    /// panel can temporarily hide the BPM label) — without this fallback,
    /// a single missed read would blank the live position each frame and
    /// make the UI wrongly claim the track isn't calibrated, even though
    /// the actual calibration (phraseClock.downbeatOffsetSeconds) never
    /// changed. Cleared on genuine track change so a stale tempo can't
    /// leak into the next track.
    private var lastKnownTempo1: (bpm: Double, percent: Double)?
    private var lastKnownTempo2: (bpm: Double, percent: Double)?
    /// Same view-dependent-visibility problem as the tempo cache above, but
    /// for elapsed/remaining time specifically — this is the one that
    /// actually caused the "reverts to uncalibrated" bug (2026-07-20):
    /// TimeInterpolator.update() wipes its baseline the instant it's handed
    /// a `nil` elapsedTime/remainingTime, which happens whenever djay's
    /// current view hides those labels (e.g. expanding the library panel).
    /// Substituting the last-known string keeps the interpolator seeing
    /// "unchanged" input, so it just keeps extrapolating through the gap
    /// instead of going blank.
    private var lastKnownElapsedTime1: String?
    private var lastKnownRemainingTime1: String?
    private var lastKnownElapsedTime2: String?
    private var lastKnownRemainingTime2: String?
    /// Duration from djay's analysis cache. This lets remaining-only deck
    /// layouts recover elapsed time as `duration - remaining`.
    private var analyzedDuration1: Double?
    private var analyzedDuration2: Double?
    /// Invalidates an in-flight automatic lookup when the DJ calibrates
    /// manually before that lookup completes.
    private var manualCalibrationGeneration1 = 0
    private var manualCalibrationGeneration2 = 0
    private var nextLookupRetry1: Date?
    private var nextLookupRetry2: Date?
    private let store: DownbeatOffsetStore
    private let libraryLookup = DjayLibraryLookup()
    private let lookupQueue = DispatchQueue(label: "djay-library-lookup", qos: .utility)
    private var renderTimer: Timer?
    private var pollThreadRunning = false

    init(djay: DjayApp, store: DownbeatOffsetStore = DownbeatOffsetStore()) {
        self.djay = djay
        self.store = store
    }

    func startPolling() {
        pollThreadRunning = true
        let queue = DispatchQueue(label: "ax-poll", qos: .userInitiated)
        let element = djay.element
        queue.async { [weak self] in
            while self?.pollThreadRunning == true {
                let d1 = getDeckInfo(app: element, deckNumber: 1)
                let d2 = getDeckInfo(app: element, deckNumber: 2)
                DispatchQueue.main.async { self?.handleAXPoll(deck1: d1, deck2: d2) }
                Thread.sleep(forTimeInterval: 0.125)
            }
        }

        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    func stopPolling() {
        pollThreadRunning = false
        renderTimer?.invalidate()
        renderTimer = nil
    }

    private func handleAXPoll(deck1: DeckInfo, deck2: DeckInfo) {
        var d1 = deck1
        d1.isPlaying = playDebounce1.update(isPlaying: deck1.isPlaying)
        var d2 = deck2
        d2.isPlaying = playDebounce2.update(isPlaying: deck2.isPlaying)

        // TEMPORARY diagnostic (2026-07-31) — real user report, not yet
        // reproduced/explained: the phrase counter visibly jumped around
        // (phrase 0→5→0, alternating cue/press-play display) on a deck the
        // user confirms was genuinely paused throughout, at a static
        // elapsed position, the whole time — ruling out the first, more
        // mundane theory (a real brief cue-preview hold, which would
        // legitimately cause exactly this). If it's not that, the
        // remaining candidates are a transient AX misread feeding a wrong
        // elapsed/tempo value into `TimeInterpolator`, or the two decks'
        // data getting momentarily crossed — both hard to pin down without
        // catching it in the act. This logs ONLY the anomalous case (a
        // deck debounced as paused whose elapsed-time STRING still changed
        // since the last poll — which shouldn't be possible if it's
        // genuinely paused and nothing misread anything) rather than every
        // poll, to stay small enough to actually read. Remove once the
        // cause is found — see CLAUDE.md.
        logPausedElapsedDriftIfAny(deck: 1, debouncedIsPlaying: d1.isPlaying, rawIsPlaying: deck1.isPlaying, newElapsed: d1.elapsedTime, lastKnownElapsed: lastKnownElapsedTime1, bpm: d1.bpm, bpmPercent: d1.bpmPercent)
        logPausedElapsedDriftIfAny(deck: 2, debouncedIsPlaying: d2.isPlaying, rawIsPlaying: deck2.isPlaying, newElapsed: d2.elapsedTime, lastKnownElapsed: lastKnownElapsedTime2, bpm: d2.bpm, bpmPercent: d2.bpmPercent)

        let elapsedTime1 = d1.elapsedTime ?? lastKnownElapsedTime1
        let remainingTime1 = d1.remainingTime ?? lastKnownRemainingTime1
        if let e = d1.elapsedTime { lastKnownElapsedTime1 = e }
        if let r = d1.remainingTime { lastKnownRemainingTime1 = r }
        let elapsedTime2 = d2.elapsedTime ?? lastKnownElapsedTime2
        let remainingTime2 = d2.remainingTime ?? lastKnownRemainingTime2
        if let e = d2.elapsedTime { lastKnownElapsedTime2 = e }
        if let r = d2.remainingTime { lastKnownRemainingTime2 = r }

        interp1.update(
            elapsedTime: elapsedTime1, remainingTime: remainingTime1,
            knownDuration: analyzedDuration1, isPlaying: d1.isPlaying, bpmPercent: d1.bpmPercent
        )
        interp2.update(
            elapsedTime: elapsedTime2, remainingTime: remainingTime2,
            knownDuration: analyzedDuration2, isPlaying: d2.isPlaying, bpmPercent: d2.bpmPercent
        )

        if let bpm = PhraseClock.parseBPM(d1.bpm) {
            lastKnownTempo1 = (bpm, PhraseClock.parsePercent(d1.bpmPercent))
        }
        if let bpm = PhraseClock.parseBPM(d2.bpm) {
            lastKnownTempo2 = (bpm, PhraseClock.parsePercent(d2.bpmPercent))
        }

        handleTrackChange(deck: 1, info: d1)
        handleTrackChange(deck: 2, info: d2)

        deck1Info = d1
        deck2Info = d2
    }

    /// TEMPORARY diagnostic — see the call site's comment in `handleAXPoll`.
    /// Appends one line to `~/djay-phrase-tool/data/paused-drift-debug.log`
    /// only when a deck the debouncer reports as PAUSED has a
    /// newly-read elapsed-time string that differs from the last one —
    /// the exact, otherwise-unexplained anomaly being chased. Silent/cheap
    /// the rest of the time (a single string comparison per poll).
    private func logPausedElapsedDriftIfAny(
        deck: Int, debouncedIsPlaying: Bool, rawIsPlaying: Bool,
        newElapsed: String?, lastKnownElapsed: String?, bpm: String?, bpmPercent: String?
    ) {
        guard !debouncedIsPlaying,
              let newElapsed, let lastKnownElapsed,
              newElapsed != lastKnownElapsed
        else { return }
        let line = "\(Date()) deck=\(deck) debouncedIsPlaying=\(debouncedIsPlaying) rawIsPlaying=\(rawIsPlaying) lastKnownElapsed=\(lastKnownElapsed) newElapsed=\(newElapsed) bpm=\(bpm ?? "nil") bpmPercent=\(bpmPercent ?? "nil")\n"
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("djay-phrase-tool/data")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let logURL = dir.appendingPathComponent("paused-drift-debug.log")
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8)!)
            try? handle.close()
        } else {
            try? line.write(to: logURL, atomically: true, encoding: .utf8)
        }
    }

    /// Reacts to genuine title/artist changes and retries a failed lookup
    /// after a short delay. Transient nil AX reads still preserve the live
    /// calibration because they never enter this method.
    ///
    /// Calibration priority: manual calibration (this exact artist+title
    /// previously tuned with ⌃⌥1/⌃⌥2) always wins, since it's an explicit
    /// user override. Otherwise, look up djay's own analysis (BPM + first
    /// downbeat — see DjayBridge/DjayLibraryLookup.swift) asynchronously so
    /// most tracks never need manual calibration at all.
    private func handleTrackChange(deck: Int, info: DeckInfo) {
        // Artist is NOT required (2026-08-01, real user report — a track
        // whose title displayed correctly but stayed on "Searching djay's
        // database…" forever): confirmed directly against the live
        // database that this track's own stored artist is the empty
        // string (djay itself shows it with no artist). `DeckParser`
        // never populates `info.artist` for an empty AX value (its
        // `!value.isEmpty` guard), so this deck's `info.artist` was `nil`
        // — and requiring it here meant the function returned before ever
        // attempting a lookup, even though the track WAS fully analyzed
        // and findable by title alone (verified: its stored artist is
        // also `""`, so an empty-string lookup artist matches it exactly
        // via `artistsMatch`). Falling back to `""` lets every downstream
        // call (already typed as non-optional `artist: String`) proceed
        // as it would for any other track.
        guard let title = info.title else { return }
        let prevTitle = deck == 1 ? previousTitle1 : previousTitle2
        let prevArtist = deck == 1 ? previousArtist1 : previousArtist2
        // Preserve the last artist when AX briefly hides only that field.
        // A genuinely new artistless title still starts with an empty value.
        let artist = info.artist ?? (title == prevTitle ? (prevArtist ?? "") : "")
        let trackChanged = title != prevTitle || artist != prevArtist
        let retryAt = deck == 1 ? nextLookupRetry1 : nextLookupRetry2
        let retryDue = !trackChanged && retryAt.map { Date() >= $0 } == true
        guard trackChanged || retryDue else { return }

        if deck == 1 {
            nextLookupRetry1 = nil
        } else {
            nextLookupRetry2 = nil
        }

        if trackChanged {
            if deck == 1 {
                previousTitle1 = title; previousArtist1 = artist
                lastKnownTempo1 = nil; lastKnownElapsedTime1 = nil; lastKnownRemainingTime1 = nil
                analyzedDuration1 = nil
            } else {
                previousTitle2 = title; previousArtist2 = artist
                lastKnownTempo2 = nil; lastKnownElapsedTime2 = nil; lastKnownRemainingTime2 = nil
                analyzedDuration2 = nil
            }
        }

        // Duration disambiguates same-title+artist tracks that exist in
        // djay under several identities. Best-effort: nil when the current
        // view does not expose both time labels.
        let durationHint = Self.durationHint(from: info)

        if trackChanged {
            fetchStructure(deck: deck, title: title, artist: artist, durationHint: durationHint)
            fetchCuePoints(deck: deck, title: title, artist: artist, durationHint: durationHint)
        }

        if let entry = store.lookup(artist: artist, title: title) {
            apply(deck: deck, offset: entry.elapsedSecondsAtDownbeat,
                  beatsPerPhrase: entry.beatsPerPhrase, source: L.t("manuel", "manual"))
            return
        }

        apply(deck: deck, offset: nil, beatsPerPhrase: nil, source: nil)
        let manualCalibrationGeneration = deck == 1
            ? manualCalibrationGeneration1
            : manualCalibrationGeneration2
        lookupQueue.async { [weak self] in
            let result = self?.libraryLookup.lookup(artist: artist, title: title, durationHint: durationHint)
            // Checked alongside the lookup itself (not once at startup):
            // this can flip mid-session if the user grants the permission
            // in response to the popup after already launching — see
            // `DjayLibraryLookup.checkDataAccess`'s doc comment for the
            // real report this answers (skymakai, forum #23: permission
            // popup + a track confirmed analyzed in djay, panel stuck on
            // "Searching…" forever with no way to tell the two failure
            // modes apart).
            let accessStatus: DjayLibraryLookup.DataAccessStatus? = result != nil ? .ok : self?.libraryLookup.checkDataAccess()
            DispatchQueue.main.async {
                guard let self else { return }
                if let accessStatus { self.dataAccessStatus = accessStatus }
                // The deck may have moved on to a different track while the
                // (disk-bound) lookup was running — don't apply a stale result.
                //
                // Preserve the captured artist when AX temporarily hides the
                // artist field, while normalizing genuinely artistless tracks
                // to the same empty string used by the lookup.
                let currentInfo = deck == 1 ? self.deck1Info : self.deck2Info
                let currentArtist = currentInfo.artist
                    ?? (currentInfo.title == title ? artist : "")
                guard currentInfo.title == title, currentArtist == artist else {
                    return
                }
                let currentManualGeneration = deck == 1
                    ? self.manualCalibrationGeneration1
                    : self.manualCalibrationGeneration2
                guard currentManualGeneration == manualCalibrationGeneration else { return }
                guard let result else {
                    let retryAt = Date().addingTimeInterval(5)
                    if deck == 1 {
                        self.nextLookupRetry1 = retryAt
                    } else {
                        self.nextLookupRetry2 = retryAt
                    }
                    return
                }
                if deck == 1 {
                    self.analyzedDuration1 = result.durationSeconds
                } else {
                    self.analyzedDuration2 = result.durationSeconds
                }
                let origin = result.isManualGridEdit ? L.t("djay, grille corrigée", "djay, corrected grid") : L.t("djay, auto-détecté", "djay, auto-detected")
                self.apply(
                    deck: deck, offset: result.downbeatOffsetSeconds, beatsPerPhrase: nil,
                    source: "\(origin) (\(result.source), \(String(format: "%.1f", result.bpm)) BPM)"
                )
                if !trackChanged {
                    self.fetchStructure(
                        deck: deck, title: title, artist: artist, durationHint: durationHint
                    )
                    self.fetchCuePoints(
                        deck: deck, title: title, artist: artist, durationHint: durationHint
                    )
                }
            }
        }
    }

    private func apply(deck: Int, offset: Double?, beatsPerPhrase: Int?, source: String?) {
        if deck == 1 {
            phraseClock1.downbeatOffsetSeconds = offset
            deck1CalibrationSource = source
            if let beatsPerPhrase { deck1BeatsPerPhrase = beatsPerPhrase }
        } else {
            phraseClock2.downbeatOffsetSeconds = offset
            deck2CalibrationSource = source
            if let beatsPerPhrase { deck2BeatsPerPhrase = beatsPerPhrase }
        }
    }

    /// Volet 3 structure (sections + transitions) — independent of downbeat
    /// calibration, so fetched unconditionally on every track change.
    private func fetchStructure(deck: Int, title: String, artist: String, durationHint: Double?) {
        if deck == 1 { deck1StructureInfo = nil } else { deck2StructureInfo = nil }
        lookupQueue.async { [weak self] in
            let result = self?.libraryLookup.lookupStructure(artist: artist, title: title, durationHint: durationHint)
            DispatchQueue.main.async {
                guard let self else { return }
                let currentInfo = deck == 1 ? self.deck1Info : self.deck2Info
                let currentArtist = currentInfo.artist
                    ?? (currentInfo.title == title ? artist : "")
                guard currentInfo.title == title, currentArtist == artist else { return }
                if deck == 1 { self.deck1StructureInfo = result } else { self.deck2StructureInfo = result }
            }
        }
    }

    /// The DJ's own cue points — independent of downbeat calibration and
    /// of the structure lookup above, fetched unconditionally on every
    /// track change, same pattern as `fetchStructure`.
    private func fetchCuePoints(deck: Int, title: String, artist: String, durationHint: Double?) {
        if deck == 1 { deck1CuePoints = [] } else { deck2CuePoints = [] }
        lookupQueue.async { [weak self] in
            let result = self?.libraryLookup.lookupCuePoints(artist: artist, title: title, durationHint: durationHint)
            DispatchQueue.main.async {
                guard let self else { return }
                let currentInfo = deck == 1 ? self.deck1Info : self.deck2Info
                let currentArtist = currentInfo.artist
                    ?? (currentInfo.title == title ? artist : "")
                guard currentInfo.title == title, currentArtist == artist else { return }
                if deck == 1 { self.deck1CuePoints = result ?? [] } else { self.deck2CuePoints = result ?? [] }
            }
        }
    }

    private static func durationHint(from info: DeckInfo) -> Double? {
        guard let elapsedStr = info.elapsedTime, let remainingStr = info.remainingTime,
              let elapsed = TimeInterpolator.parseTime(elapsedStr),
              let remaining = TimeInterpolator.parseTime(remainingStr)
        else { return nil }
        return elapsed + remaining
    }

    private func tick() {
        let elapsed1 = interp1.interpolatedElapsed()
        let elapsed2 = interp2.interpolatedElapsed()
        deck1Elapsed = elapsed1
        deck2Elapsed = elapsed2
        deck1Position = position(elapsed: elapsed1, info: deck1Info, clock: phraseClock1, fallback: lastKnownTempo1)
        deck2Position = position(elapsed: elapsed2, info: deck2Info, clock: phraseClock2, fallback: lastKnownTempo2)
        deck1NextPhraseBar = nextPhraseBar(elapsed: elapsed1, position: deck1Position, info: deck1StructureInfo)
        deck2NextPhraseBar = nextPhraseBar(elapsed: elapsed2, position: deck2Position, info: deck2StructureInfo)
        deck1CurrentSection = currentSection(elapsed: elapsed1, info: deck1StructureInfo)
        deck2CurrentSection = currentSection(elapsed: elapsed2, info: deck2StructureInfo)
        deck1EnergyLevel = currentEnergy(elapsed: elapsed1, info: deck1StructureInfo)
        deck2EnergyLevel = currentEnergy(elapsed: elapsed2, info: deck2StructureInfo)
        deck1UpcomingCue = upcomingCue(elapsed: elapsed1, cues: deck1CuePoints, info: deck1StructureInfo)
        deck2UpcomingCue = upcomingCue(elapsed: elapsed2, cues: deck2CuePoints, info: deck2StructureInfo)

        deck1PressPlayIn = pressPlayHint(paused: 1, playing: 2)
        deck2PressPlayIn = pressPlayHint(paused: 2, playing: 1)
    }

    /// Seconds until `playing`'s next phrase boundary, surfaced for
    /// `paused` — nil unless `paused` is actually paused, `playing` is
    /// actually playing, and both have a computable position.
    private func pressPlayHint(paused: Int, playing: Int) -> PressPlayHint? {
        let pausedInfo = paused == 1 ? deck1Info : deck2Info
        let playingInfo = playing == 1 ? deck1Info : deck2Info
        guard !pausedInfo.isPlaying, playingInfo.isPlaying,
              (paused == 1 ? deck1Position : deck2Position) != nil
        else { return nil }
        let playingPosition = playing == 1 ? deck1Position : deck2Position
        guard let secondsUntil = playingPosition?.secondsUntilNextPhrase else { return nil }

        var bar: Int?
        let playingElapsed = playing == 1 ? deck1Elapsed : deck2Elapsed
        let playingStructureInfo = playing == 1 ? deck1StructureInfo : deck2StructureInfo
        if let playingElapsed, let playingStructureInfo {
            bar = barNumber(at: playingElapsed + secondsUntil, info: playingStructureInfo)
        }

        var pausedBar: Int?
        let pausedElapsed = paused == 1 ? deck1Elapsed : deck2Elapsed
        let pausedStructureInfo = paused == 1 ? deck1StructureInfo : deck2StructureInfo
        if let pausedElapsed, let pausedStructureInfo {
            // `barNumber` returns nil before the track's first downbeat
            // (no bar is defined yet there) — correct for most uses, but
            // reported confusing here: a deck cued at/near the very start
            // (before its own downbeat, a common few-hundred-ms case) showed
            // "mesure ?" instead of the obviously-intended "mesure 1" it's
            // about to reach.
            pausedBar = barNumber(at: pausedElapsed, info: pausedStructureInfo) ?? (pausedElapsed < pausedStructureInfo.downbeatOffsetSeconds ? 1 : nil)
        }

        return PressPlayHint(secondsUntil: secondsUntil, barNumber: bar, playingDeckNumber: playing, pausedBarNumber: pausedBar)
    }

    /// Just the section badge (INTRO/GROOVE/BREAK/DROP/OUTRO) — the
    /// auto-detected-transition countdown this used to also compute was
    /// removed 2026-07-27 (forum #18 feedback), the badge itself wasn't.
    private func currentSection(elapsed: Double?, info: DjayStructureInfo?) -> StructureBar.Section? {
        guard let elapsed, let info else { return nil }
        return info.bars.last(where: { $0.startTime <= elapsed })?.section
    }

    /// 1-indexed bar (mesure) number containing `time`, computed straight
    /// from the beatgrid (bpm + downbeat) — independent of `info.bars`,
    /// which may be empty/shorter than the full track. Nil before the
    /// first downbeat.
    /// 2026-07-20, third fix. First attempt: assumed a floating-point
    /// epsilon explained an off-by-one on "Carroussel" — wrong, the error
    /// actually grew across the track (1 bar off at bar 17, 2 at bar 31, 0
    /// at bar 33, 6 at bar 93), which a rounding bug can't produce. Second
    /// attempt: counted raw entries in `beatTimes` instead of assuming a
    /// constant tempo — still gave the exact same wrong numbers, which is
    /// what led to the real cause (the user's own suggestion): djay's beat
    /// tracker doesn't emit an entry for every real beat, it skips ones
    /// with no clear onset (a quiet passage, a pad-only breakdown), so
    /// counting array entries undercounts across any such gap regardless
    /// of method. Fixed by using `beatIndexOffset`, which estimates the
    /// true beat number at each entry by rounding gaps to the nearest
    /// whole number of beats instead of always stepping by one.
    /// The absolute bar number the NEXT phrase boundary lands on — just
    /// `barNumber(at:)` evaluated at (now + time remaining), reusing the
    /// same real-beat-counting method as every other countdown in this
    /// file rather than a cheaper phrase-clock-only estimate (which
    /// doesn't correct for gaps in djay's own beat detection — see the
    /// "Carroussel" bug write-up on `barNumber(at:info:)` right below).
    private func nextPhraseBar(elapsed: Double?, position: PhraseClock.Position?, info: DjayStructureInfo?) -> Int? {
        guard let elapsed, let position, let info else { return nil }
        return barNumber(at: elapsed + position.secondsUntilNextPhrase, info: info)
    }

    private func barNumber(at time: Double, info: DjayStructureInfo) -> Int? {
        guard !info.beatTimes.isEmpty, time >= info.downbeatOffsetSeconds else { return nil }
        guard let nearestBeat = Self.nearestBeatIndex(time, in: info.beatTimes) else { return nil }
        let beatsFromDownbeat = info.beatIndexOffset[nearestBeat] - info.beatIndexOffset[info.firstDownbeatIndex]
        guard beatsFromDownbeat >= 0 else { return nil }
        return beatsFromDownbeat / 4 + 1
    }

    /// Binary search for the beat closest to `time` in an ascending-sorted
    /// beat time array.
    private static func nearestBeatIndex(_ time: Double, in beatTimes: [Double]) -> Int? {
        guard !beatTimes.isEmpty else { return nil }
        var lo = 0
        var hi = beatTimes.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if beatTimes[mid] < time { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(beatTimes[lo - 1] - time) < abs(beatTimes[lo] - time) {
            return lo - 1
        }
        return lo
    }

    private func currentEnergy(elapsed: Double?, info: DjayStructureInfo?) -> Int? {
        guard let elapsed, let info else { return nil }
        return info.phraseEnergies.last(where: { $0.startTime <= elapsed })?.energyLevel
    }

    /// `info` (the structure lookup) supplies the beatgrid used for
    /// `barNumber` — cue points themselves come from a separate lookup
    /// (`deck1CuePoints`/`deck2CuePoints`), but bar-counting needs the same
    /// beat data either way, so this reuses `info` rather than duplicating
    /// a second beatgrid fetch just for cue points.
    private func upcomingCue(elapsed: Double?, cues: [Double], info: DjayStructureInfo?) -> UpcomingCue? {
        guard let elapsed else { return nil }
        guard let next = cues.filter({ $0 > elapsed }).min() else { return nil }
        let bar = info.flatMap { barNumber(at: next, info: $0) }
        return UpcomingCue(secondsUntil: next - elapsed, barNumber: bar)
    }

    private func position(
        elapsed: Double?, info: DeckInfo, clock: PhraseClock, fallback: (bpm: Double, percent: Double)?
    ) -> PhraseClock.Position? {
        guard let elapsed else { return nil }
        let tempo: (bpm: Double, percent: Double)
        if let bpm = PhraseClock.parseBPM(info.bpm) {
            tempo = (bpm, PhraseClock.parsePercent(info.bpmPercent))
        } else if let fallback {
            tempo = fallback
        } else {
            return nil
        }
        return clock.position(elapsed: elapsed, rawBPM: tempo.bpm, bpmPercent: tempo.percent)
    }

    /// This instant becomes beat 1 / bar 1 / phrase 1 for the given deck.
    func calibrateDownbeat(deck: Int) {
        let elapsed = deck == 1 ? interp1.interpolatedElapsed() : interp2.interpolatedElapsed()
        guard let e = elapsed else { return }
        if deck == 1 {
            manualCalibrationGeneration1 += 1
        } else {
            manualCalibrationGeneration2 += 1
        }

        if deck == 1 { phraseClock1.downbeatOffsetSeconds = e; deck1CalibrationSource = L.t("manuel", "manual") }
        else { phraseClock2.downbeatOffsetSeconds = e; deck2CalibrationSource = L.t("manuel", "manual") }

        let info = deck == 1 ? deck1Info : deck2Info
        // Artist not required — see `handleTrackChange`'s comment on the
        // same fix. `DownbeatOffsetStore` already accepts `artist:
        // String?` and normalizes nil/empty consistently on its own.
        guard let title = info.title else { return }
        let artist = info.artist
        let bpm = PhraseClock.parseBPM(info.bpm)
        store.upsert(
            artist: artist, title: title, elapsedSecondsAtDownbeat: e,
            beatsPerPhrase: deck == 1 ? deck1BeatsPerPhrase : deck2BeatsPerPhrase,
            bpmAtCalibration: bpm
        )
    }


    /// Triggered by the 16/32 picker's `didSet` — was writing to `store`
    /// unconditionally, for ANY calibration source (auto djay lookup,
    /// djay's own corrected grid, or manual). That silently turned an
    /// auto-calibrated track into what `handleTrackChange`'s
    /// `store.lookup` treats as a manually-calibrated one from then on —
    /// found 2026-07-27 from a user report: reloading a track (never
    /// calibrated with ⌃⌥1/⌃⌥2) started showing "manuel"/"manual" after
    /// simply toggling 16↔32 on it once. Gated to only persist when this
    /// deck's calibration source IS already the manual one, matching what
    /// `handleTrackChange` will actually treat a hit here as meaning.
    /// Trade-off: the 16/32 choice is no longer remembered across reloads
    /// for an auto-calibrated track (only for a manually-calibrated one) —
    /// there was never a separate place to remember "just the picker
    /// preference" without implying a manual offset override too.
    private func persistPref(deck: Int) {
        let source = deck == 1 ? deck1CalibrationSource : deck2CalibrationSource
        guard source == L.t("manuel", "manual") else { return }
        let info = deck == 1 ? deck1Info : deck2Info
        let clock = deck == 1 ? phraseClock1 : phraseClock2
        // Artist not required — see `handleTrackChange`'s comment on the
        // same fix.
        guard let title = info.title,
              let offset = clock.downbeatOffsetSeconds else { return }
        let artist = info.artist
        store.upsert(
            artist: artist, title: title, elapsedSecondsAtDownbeat: offset,
            beatsPerPhrase: deck == 1 ? deck1BeatsPerPhrase : deck2BeatsPerPhrase
        )
    }
}
