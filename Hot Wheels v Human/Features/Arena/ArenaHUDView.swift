//
//  ArenaHUDView.swift
//  Hot Wheels v Human
//
//  Overlay for the arena: big countdown numerals, per-racer banners,
//  results table. Kid-first: huge type, no walls of text.
//

import SwiftUI
import SwiftData

struct ArenaHUDView: View {
    let session: RaceSession
    var mobileHost = false
    @Environment(\.modelContext) private var modelContext
    /// The time to beat, read once when the results panel appears — before
    /// this race is filed, so the run that just set the record still gets to
    /// be compared against the old one.
    @State private var previousBest: TimeInterval?
    @State private var filedRace: UUID?
    /// "Race 2 of 5" when a drafted series is running (nil = single race).
    var seriesLabel: String?
    /// Bottom clearance for the race clock — the driver's-seat dashboard
    /// parks along the bottom edge and the clock would land behind it.
    var bottomInset: CGFloat = 0

    private var bannerSpacing: CGFloat? {
        #if os(tvOS)
        16
        #else
        nil
        #endif
    }

    var body: some View {
        ZStack {
            if session.phase == .countdown {
                Text(session.countdownValue > 0 ? "\(session.countdownValue)" : "GO!")
                    .font(.system(size: 160, weight: .black, design: .rounded))
                    .foregroundStyle(.yellow)
                    .shadow(radius: 8)
                    .transition(.scale)
            }

            VStack {
                HStack(spacing: bannerSpacing) {
                    ForEach(session.racers) { racer in
                        if mobileHost {
                            VStack(spacing: 4) {
                                Text(racer.design.name).lineLimit(1).minimumScaleFactor(0.75)
                                ProgressView(value: min(max(racer.progress, 0), 1))
                                    .tint(racer.boosting ? .orange : .yellow)
                            }
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .padding(8).frame(maxWidth: 148)
                            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
                        } else {
                            racerBanner(racer)
                            #if os(tvOS)
                                .overlay(alignment: .topLeading) {
                                    if let seat = session.racers.firstIndex(where: { $0.id == racer.id }) {
                                        TVRacerKey(seat: seat)
                                    }
                                }
                            #endif
                        }
                    }
                }
                #if os(tvOS)
                // Leave the inset and the full-width camera actions clear
                // even with four long custom car names at the starting line.
                .padding(.leading, session.racers.count > 2 ? 268 : 0)
                .padding(.trailing, session.racers.count > 2 ? 560 : 0)
                #endif
                .padding(.top, 8)
                .padding(.horizontal, mobileHost ? 10 : 0)
                Spacer()
                if !mobileHost, session.phase == .racing {
                    Text(String(format: "%.1f s", session.raceClock))
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.bottom, 8 + bottomInset)
                }
            }

            if !mobileHost, session.phase == .results {
                // Docked, not centred: the arena camera swings the cars into
                // the other two thirds so the breakdown stays watchable.
                HStack {
                    Spacer(minLength: 0)
                    resultsPanel
                        .frame(maxWidth: 560)
                        .padding(.trailing, 24)
                }
            }
        }
        .onChange(of: session.phase) { fileResults() }
        .onAppear { fileResults() }
    }

    /// Read the old record, then file every finisher's time. Guarded on the
    /// track id so a redraw can't file the same race twice, and skipped
    /// entirely for Test Mode, whose cars aren't anybody's.
    private func fileResults() {
        guard session.phase == .results,
              session.config.mode != .test,
              let trackID = session.trackID,
              let resultID = session.completedResult?.id,
              filedRace != resultID else { return }
        filedRace = resultID
        previousBest = modelContext.bestTime(onTrack: trackID)
        for racer in session.racers {
            guard let seconds = RaceShareResult.validTime(racer.finishTime) else { continue }
            modelContext.recordFinish(trackID: trackID,
                                      carName: racer.design.name,
                                      seconds: seconds)
        }
    }

    /// The record line under the results table: a new best if this race beat
    /// what was there (or set the first one), otherwise the time still to
    /// beat. Nothing at all in Test Mode, which files nothing.
    @ViewBuilder private var recordLine: some View {
        if session.config.mode != .test,
           let winning = ranked.first(where: { RaceShareResult.validTime($0.finishTime) != nil })?.finishTime {
            if let previousBest, previousBest <= winning {
                Label("Track best " + RaceReadout.elapsed(previousBest),
                      systemImage: "stopwatch")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                Label("NEW TRACK RECORD! " + RaceReadout.elapsed(winning),
                      systemImage: "star.fill")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundStyle(.yellow)
            }
        }
    }

    private func racerBanner(_ racer: RaceSession.Racer) -> some View {
        VStack(spacing: 4) {
            Text(racer.design.name)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 240)
            if racer.boosting, racer.finishTime == nil, !racer.isOut {
                Label("Boosting", systemImage: "flame.fill")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(.yellow)
                    .accessibilityIdentifier(racer.isAI ? "race-ai-boosting" : "race-player-boosting")
            }
            #if !os(tvOS)
            HStack(spacing: 2) {
                if racer.livesLeft > 20 {
                    Text("∞").font(.title2)      // test mode
                } else {
                    ForEach(0..<max(racer.livesLeft, 0), id: \.self) { _ in
                        Image(systemName: "car.fill").font(.system(size: 14))
                    }
                }
            }
            #endif
            ProgressView(value: min(max(racer.progress, 0), 1))
                .tint(.yellow)
                .frame(width: 140)
            Text(racer.speedLabel)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
        }
        .padding(12)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.white)
    }

    /// Finishers by time, then the wrecked (a kid's first question is
    /// "who won?!" — answer it in headline type, keep failure funny).
    private var ranked: [RaceSession.Racer] {
        session.rankedRacers
    }

    /// Rail mode is the mode we ship, and it finishes clean: a race where
    /// nobody crashed printed a column of zeroes, which reads as a scoreboard
    /// for something that never happens. The column shows up on the races
    /// that earned it.
    private var anyCrashes: Bool { session.racers.contains { $0.crashes > 0 } }

    private var resultsPanel: some View {
        let ranked = ranked
        let showSplits = ranked.contains { $0.bestThird != nil }
        let winner = ranked.first(where: { RaceShareResult.validTime($0.finishTime) != nil })
        #if os(tvOS)
        let winningLane = session.racers.firstIndex { $0.id == winner?.id } ?? 0
        let stage = TVStuntStage.Recipe.finish(won: winner != nil, lane: winningLane)
        #endif
        return VStack(spacing: 12) {
            if let seriesLabel {
                Text(seriesLabel)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
            #if os(tvOS)
            VStack(alignment: .leading, spacing: 8) {
                Label("CHECKERED FLAG", systemImage: "flag.checkered")
                    .font(TVStuntStage.TypeRamp.plate)
                    .tracking(2)
                    .foregroundStyle(stage.light)
                    .accessibilityHidden(true)
                if let winner {
                    Label("\(winner.design.name.uppercased()) WINS!", systemImage: "trophy.fill")
                        .font(.system(size: 44, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Label("EVERYBODY CRASHED!", systemImage: "burst.fill")
                        .font(.system(size: 38, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
            Rectangle()
                .fill(stage.light.opacity(0.5))
                .frame(height: 2)
                .accessibilityHidden(true)
            #else
            if let winner {
                Label("\(winner.design.name.uppercased()) WINS!", systemImage: "trophy.fill")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(.yellow)
            } else {
                Label("EVERYBODY CRASHED!", systemImage: "burst.fill")
                    .font(.system(size: 38, weight: .black, design: .rounded))
                    .foregroundStyle(.orange)
            }
            #endif
            Grid(horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text("Car").bold()
                    Text("Elapsed").bold()
                    Text("Top speed").bold()
                    if anyCrashes { Text("Crashes").bold() }
                    if showSplits { Text("Best third").bold() }
                }
                ForEach(ranked) { racer in
                    GridRow {
                        HStack(spacing: 6) {
                            if racer.id == winner?.id {
                                Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                            }
                            Text(racer.design.name).lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 180)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Text(RaceReadout.elapsed(racer.finishTime))
                        Text(RaceReadout.peak(racer.topSpeed))
                        if anyCrashes { Text("\(racer.crashes)") }
                        if showSplits { Text(racer.bestThird?.label ?? "—") }
                    }
                }
            }
            .font(.system(size: 19, design: .rounded))
            recordLine
            #if os(tvOS)
            Text(seriesLabel == nil
                 ? "Select \(Image(systemName: "arrow.clockwise")) REMATCH to go again!"
                 : "Select \(Image(systemName: "arrow.clockwise")) NEXT RACE for the next track!")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.yellow)
            #else
            Text(seriesLabel == nil
                 ? "Press \(Image(systemName: "arrow.clockwise")) REMATCH on your iPad to go again!"
                 : "Press \(Image(systemName: "arrow.clockwise")) NEXT RACE for the next track!")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.yellow)
            #endif
        }
        .padding(22)
        #if os(tvOS)
        .background {
            TVStuntStage(recipe: stage)
                .id(session.completedResult?.id)
                .clipShape(RoundedRectangle(cornerRadius: 24))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(stage.light.opacity(0.35), lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #else
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 24))
        #endif
        .foregroundStyle(.white)
        .accessibilityIdentifier("race-results")
    }
}
