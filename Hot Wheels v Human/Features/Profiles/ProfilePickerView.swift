//
//  ProfilePickerView.swift
//  Hot Wheels v Human
//
//  "Who's playing?" — Netflix-kids-style local profiles, no accounts.
//  Cold launch lands here (one tap in), the home-screen chip comes back.
//  Picking a profile also loads its last-used character into AppModel.
//

import SwiftUI
import SwiftData

struct ProfilePickerView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \KidProfileRecord.name) private var records: [KidProfileRecord]
    @State private var creating = false
    @State private var deleteFailed = false
    @HWReduceMotion private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(tvOS)
    @FocusState private var playFocused: Bool
    #endif

    private var lastProfileID: UUID? {
        HWTestSession.defaults.string(forKey: "lastProfileID").flatMap(UUID.init)
    }

    // Only ever 3–6 people here, so no grid: the tiles orbit a shared center,
    // each on its own gentle bob, inside a wobbling blob outline. One
    // TimelineView drives every motion off wall-clock time — no timers, no
    // animation state to keep in sync.
    var body: some View {
        NavigationStack {
            #if os(tvOS)
            tvBody
            #else
            iPadBody
            #endif
        }
    }

    private var iPadBody: some View {
        VStack(spacing: 8) {
            launchHeader
                .padding(.horizontal, 32)
                .padding(.top, 24)
            GeometryReader { geo in
                if dynamicTypeSize.isAccessibilitySize || geo.size.width < 640 {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 24)], spacing: 24) {
                            ForEach(records) { profileTile($0, seed: 0, time: 0) }
                            newProfileTile(seed: 0, time: 0)
                        }.padding(24)
                    }
                } else {
                    TimelineView(.animation(paused: reduceMotion)) { timeline in
                        orbit(in: geo.size,
                              time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.09, green: 0.10, blue: 0.16))
        .foregroundStyle(.white)
        .sheet(isPresented: $creating) { NewProfileSheet(onCreate: create) }
        .alert("Couldn't Remove Profile", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) { }
        } message: { Text("Please try again. Your other profiles haven't changed.") }
        .onAppear { SoundBank.shared.playMusic("workshop_ambience") }
    }

    private var launchHeader: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(AppBranding.name)
                .font(.system(.largeTitle, design: .rounded, weight: .black))
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 20) {
                NavigationLink { QuickPlayView() } label: {
                    Label("PLAY!", systemImage: "play.fill")
                        .font(.system(.title, design: .rounded, weight: .black))
                        .frame(maxWidth: .infinity, minHeight: 84)
                }
                #if os(tvOS)
                .buttonStyle(TVWorkshopButtonStyle(selected: true))
                .focused($playFocused)
                #else
                .buttonStyle(.borderedProminent)
                .tint(.yellow).foregroundStyle(.black)
                #endif
                .accessibilityIdentifier("launch-play")
                #if os(tvOS)
                NavigationLink { TVRaceDayView() } label: {
                    Label("Race Day", systemImage: "flag.checkered.2.crossed")
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .frame(maxWidth: .infinity, minHeight: 84)
                }
                .buttonStyle(TVWorkshopButtonStyle())
                .accessibilityIdentifier("launch-race-day")
                #endif
                NavigationLink { GameSettingsView() } label: {
                    Label("Settings", systemImage: "slider.horizontal.3")
                        .labelStyle(.iconOnly)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .frame(width: 72, height: 72)
                }
                #if os(tvOS)
                .buttonStyle(TVWorkshopButtonStyle())
                #else
                .buttonStyle(.bordered).tint(.white)
                #endif
                .accessibilityIdentifier("launch-settings")
            }
            #if !os(tvOS)
            NavigationLink { RaceOnTVView() } label: {
                Label("Race Nearby", systemImage: "flag.2.crossed.fill")
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent).tint(.indigo)
            .accessibilityIdentifier("launch-nearby")
            #endif
            Text("Who's playing?")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    #if os(tvOS)
    /// Stable positions let a remote's directional focus stay predictable.
    private var tvBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                launchHeader
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 32)], spacing: 32) {
                    ForEach(records) { record in
                        VStack(spacing: 18) {
                            Button { pick(record) } label: {
                                VStack(spacing: 18) {
                                    if let driver = lastUsedCharacter(of: record) {
                                        DriverGridAvatar(driver: driver).frame(width: 130, height: 130)
                                    } else {
                                        Image(systemName: "person.fill").font(.system(size: 72))
                                            .frame(width: 130, height: 130)
                                    }
                                    Text(record.name).font(.system(size: 30, weight: .heavy, design: .rounded))
                                        .multilineTextAlignment(.center)
                                }
                                .padding(24)
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(TVWorkshopButtonStyle(selected: record.id == lastProfileID))
                            .accessibilityIdentifier("tv-profile-pick-\(record.id.uuidString)")
                            Button(role: .destructive) { delete(record) } label: {
                                Label("Remove Profile", systemImage: "trash")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                            }
                            .buttonStyle(TVWorkshopButtonStyle())
                        }
                    }
                    Button { creating = true } label: {
                        VStack(spacing: 18) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 72))
                                .frame(width: 130, height: 130)
                            Text("New Racer").font(.system(size: 30, weight: .heavy, design: .rounded))
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TVWorkshopButtonStyle())
                    .accessibilityIdentifier("tv-new-profile")
                }
            }
            .padding(60)
        }
        .background(Color(red: 0.09, green: 0.10, blue: 0.16))
        .foregroundStyle(.white)
        .sheet(isPresented: $creating) { NewProfileSheet(onCreate: create) }
        .alert("Couldn't Remove Profile", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) { }
        } message: { Text("Please try again. Your other profiles haven't changed.") }
        .onAppear { SoundBank.shared.playMusic("workshop_ambience"); playFocused = true }
        .defaultFocus($playFocused, true)
    }
    #endif

    private func orbit(in size: CGSize, time: TimeInterval) -> some View {
        let count = records.count + 1                     // + the New Racer tile
        let radius = count == 1 ? 0 : min(size.width, size.height) * 0.33
        let spin = time * 0.12                            // slow ring drift, rad/s
        func place(_ index: Int) -> CGSize {
            let a = spin + Double(index) / Double(count) * 2 * .pi - .pi / 2
            let bob = sin(time * 1.6 + Double(index)) * 8 // the wiggle/dance
            return CGSize(width: cos(a) * radius, height: sin(a) * radius + bob)
        }
        return ZStack {
            ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                profileTile(record, seed: Double(index), time: time)
                    .contextMenu {
                        Button(role: .destructive) { delete(record) } label: {
                            Label("Wave goodbye", systemImage: "trash")
                        }
                    }
                    .offset(place(index))
            }
            newProfileTile(seed: Double(records.count), time: time)
                .offset(place(records.count))
        }
        .frame(width: size.width, height: size.height)
    }

    private func profileTile(_ record: KidProfileRecord,
                             seed: Double, time: TimeInterval) -> some View {
        Button {
            pick(record)
        } label: {
            VStack(spacing: 12) {
                ZStack {
                    BlobShape(phase: time, seed: seed)
                        .fill(Color(hex: record.profile?.colorHex ?? "#FFD500"))
                    if let driver = lastUsedCharacter(of: record) {
                        // 3D look from a still image, not a live scene — a
                        // RealityView per tile crashes a device (OPEN-THREADS
                        // "3D grid avatars"). DriverGridAvatar handles it.
                        DriverGridAvatar(driver: driver)
                            .clipShape(Circle())
                            .padding(20)
                    } else {
                        // No character picked yet on this profile — a symbol,
                        // not a stand-in racer, so the tile never implies a
                        // character the kid didn't choose.
                        Image(systemName: "person.fill")
                            .font(.system(size: 72, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .frame(width: 190, height: 190)
                .overlay(BlobShape(phase: time, seed: seed).stroke(
                    record.id == lastProfileID ? .yellow : .clear, lineWidth: 6))
                Text(record.name)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .lineLimit(nil)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 220)
            }
        }
        .buttonStyle(.plain)
    }

    private func newProfileTile(seed: Double, time: TimeInterval) -> some View {
        Button {
            creating = true
        } label: {
            VStack(spacing: 12) {
                BlobShape(phase: time, seed: seed)
                    .fill(.white.opacity(0.08))
                    .frame(width: 190, height: 190)
                    .overlay(Image(systemName: "plus")
                        .font(.system(size: 72, weight: .heavy)))
                Text("New Racer")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
            }
        }
        .buttonStyle(.plain)
    }

    private func pick(_ record: KidProfileRecord) {
        guard let profile = record.profile else { return }
        appModel.selectedProfile = profile
        appModel.selectedDriver = lastUsedCharacter(of: record)
        #if os(tvOS)
        TVRaceSelection.restore(profile: record.id, in: modelContext, app: appModel)
        #endif
        HWTestSession.defaults.set(record.id.uuidString, forKey: "lastProfileID")
        SoundBank.shared.play("player_join_horn")
    }

    private func lastUsedCharacter(of record: KidProfileRecord) -> DriverProfile? {
        #if os(tvOS)
        return TVRaceSelection.driver(for: record, in: modelContext)
        #else
        guard let id = record.lastUsedDriverID else { return nil }
        let descriptor = FetchDescriptor<DriverProfileRecord>(
            predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first?.profile
        #endif
    }

    /// New profile starts with a copy of a random starter character so the
    /// kid has someone to race as (and remix) immediately.
    private func create(name: String, colorHex: String) -> Bool {
        let profile = KidProfile(id: UUID(), name: name, colorHex: colorHex)
        var starter = DriverProfile.presets.randomElement()!
        starter.id = UUID()
        var insertedProfile: KidProfileRecord?
        var insertedCharacter: DriverProfileRecord?
        do {
            let profileRecord = try KidProfileRecord(profile: profile)
            let characterRecord = try DriverProfileRecord(profile: starter, ownerProfileID: profile.id)
            profileRecord.lastUsedDriverID = starter.id
            modelContext.insert(profileRecord)
            insertedProfile = profileRecord
            modelContext.insert(characterRecord)
            insertedCharacter = characterRecord
            try modelContext.save()
        } catch {
            if let insertedCharacter { modelContext.delete(insertedCharacter) }
            if let insertedProfile { modelContext.delete(insertedProfile) }
            return false
        }
        SoundBank.shared.play("confirm_sparkle")
        appModel.selectedProfile = profile
        appModel.selectedDriver = starter
        #if os(tvOS)
        TVRaceSelection.restore(profile: profile.id, in: modelContext, app: appModel)
        #endif
        HWTestSession.defaults.set(profile.id.uuidString, forKey: "lastProfileID")
        return true
    }

    private func delete(_ record: KidProfileRecord) {
        let ownerID = record.id
        var removedCharacters: [DriverProfileRecord] = []
        var deletionStarted = false
        do {
            let descriptor = FetchDescriptor<DriverProfileRecord>(predicate: #Predicate { $0.ownerProfileID == ownerID })
            removedCharacters = try modelContext.fetch(descriptor)
            for character in removedCharacters { modelContext.delete(character) }
            modelContext.delete(record)
            deletionStarted = true
            try modelContext.save()
        } catch {
            if deletionStarted {
                // Cancel only this removal; preserve other pending edits.
                modelContext.insert(record)
                for character in removedCharacters { modelContext.insert(character) }
            }
            deleteFailed = true
            return
        }
        if appModel.selectedProfile?.id == record.id {
            appModel.selectedProfile = nil
            appModel.selectedDriver = nil
        }
        #if os(tvOS)
        TVRaceSelection.clear(profile: ownerID)
        #endif
        if lastProfileID == record.id { HWTestSession.defaults.removeObject(forKey: "lastProfileID") }
        SoundBank.shared.play("piece_delete_pop")
    }

}

/// A near-circle whose edge breathes: radius modulated by two slow sines of
/// the angle plus `phase` (wall-clock time), `seed` giving each tile its own
/// rhythm. Amplitude stays under ~9% so the avatar's inset circle never pokes
/// out. 80 line segments read as smooth for a shape this size.
private struct BlobShape: Shape {
    var phase: Double
    var seed: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let base = min(rect.width, rect.height) / 2 * 0.92
        var path = Path()
        let steps = 80
        for i in 0...steps {
            let a = Double(i) / Double(steps) * 2 * .pi
            let wobble = 1
                + 0.055 * sin(3 * a + phase + seed)
                + 0.035 * sin(5 * a - phase * 0.7 + seed * 2)
            let r = base * wobble
            let point = CGPoint(x: center.x + CGFloat(cos(a) * r),
                                y: center.y + CGFloat(sin(a) * r))
            i == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

/// Name + color, nothing else — a kid can finish this in five seconds.
private struct NewProfileSheet: View {
    let onCreate: (String, String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var saveFailed = false
    @State private var name = DriverProfile.randomName()
    @State private var colorHex = DriverPalette.outfitColors.randomElement()!

    var body: some View {
        VStack(spacing: 28) {
            Text("New Racer!")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
            HStack(spacing: 12) {
                TextField("Your name", text: $name)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    #if !os(tvOS)
                    .textFieldStyle(.roundedBorder)
                    #endif
                    .frame(maxWidth: 300)
                Button {
                    name = DriverProfile.randomName()
                    SoundBank.shared.play("shuffle_dice")
                } label: {
                    Image(systemName: "dice.fill").font(.system(size: 38, weight: .bold))
                }
                .buttonStyle(.plain)
            }
            #if os(tvOS)
            TVColorPalette(title: "Profile Color", options: DriverPalette.outfitColors, selection: $colorHex)
                .frame(maxWidth: 700)
            #else
            HStack(spacing: 14) {
                ForEach(DriverPalette.outfitColors, id: \.self) { option in
                    Button {
                        colorHex = option
                        SoundBank.shared.play("ui_tap")
                    } label: {
                        Circle().fill(Color(hex: option))
                            .frame(width: 60, height: 60)
                            .overlay(Circle().stroke(
                                colorHex == option ? .yellow : .clear, lineWidth: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            #endif
            Button {
                if onCreate(name.isEmpty ? DriverProfile.randomName() : name, colorHex) { dismiss() }
                else { saveFailed = true }
            } label: {
                Label("Let's go!", systemImage: "flag.checkered")
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .frame(width: 320, height: 80)
            }
            .buttonStyle(.borderedProminent)
            .tint(.yellow)
            .foregroundStyle(.black)
            .accessibilityIdentifier("tv-profile-create")
        }
        .padding(40)
        .alert("Couldn't Save Profile", isPresented: $saveFailed) {
            Button("OK", role: .cancel) { }
        } message: { Text("Your choices are still here. Please try again.") }
        #if !os(tvOS)
        .presentationDetents([.medium])
        #endif
    }
}

#Preview {
    ProfilePickerView()
        .environment(AppModel())
        .modelContainer(for: [KidProfileRecord.self, DriverProfileRecord.self],
                        inMemory: true)
}
