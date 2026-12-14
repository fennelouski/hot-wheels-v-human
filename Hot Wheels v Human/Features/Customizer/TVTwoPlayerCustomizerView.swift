import SwiftUI

#if os(tvOS)
/// One remote, two upright workshops. Each player's car draft and chosen
/// racer survive switching between the benches before the local race.
struct TVTwoPlayerCustomizerView: View {
    @Environment(AppModel.self) private var appModel
    @State private var first = CustomizerModel()
    @State private var second = CustomizerModel()
    @State private var player = 1
    @State private var seeded = false
    // Picking the second driver's portrait must not replace the first
    // player's selection when they return home or start the next build.
    @State private var secondBench = AppModel()
    @State private var racing = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 24) {
                Text("Player \(player)'s Car")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                Spacer()
                HStack(spacing: 24) {
                    if player == 2 {
                        Button {
                            player = 1
                        } label: { Label("Player 1", systemImage: "arrow.left").padding(.horizontal, 22).frame(minHeight: 62) }
                        .buttonStyle(CarStudioButtonStyle())
                    }
                    Button {
                        if player == 1 {
                            appModel.selectedDesign = first.design
                            player = 2
                        } else {
                            appModel.playerTwoDesign = secondBench.stampedRaceDesign(car: second.design)
                            racing = true
                        }
                    } label: {
                        Label(player == 1 ? "Player 2" : "Race Together", systemImage: player == 1 ? "arrow.right" : "flag.checkered")
                            .padding(.horizontal, 22).frame(minHeight: 62)
                    }
                    .buttonStyle(CarStudioButtonStyle())
                    .accessibilityIdentifier("tv-two-player-next")
                }
                // The bench controls sit above the inspector. Extend the
                // native focus region toward its upper tools without moving
                // the visible buttons or intercepting remote directions.
                .frame(minWidth: 650, alignment: .trailing)
                .focusSection()
            }
            .font(.system(size: 26, weight: .heavy, design: .rounded))
            .padding(.horizontal, 36)
            TVCustomizerView(model: player == 1 ? first : second, isPlayerTwo: player == 2)
                .environment(player == 1 ? appModel : secondBench)
                .id(player)
                .onChange(of: secondBench.playerTwoDesign) { _, saved in
                    if let saved { appModel.playerTwoDesign = secondBench.stampedRaceDesign(car: saved) }
                }
        }
        .padding(.top, 20)
        .background(Color(red: 0.045, green: 0.085, blue: 0.09).ignoresSafeArea())
        .foregroundStyle(.white)
        .onAppear {
            guard !seeded else { return }
            seeded = true
            if let design = appModel.selectedDesign { first.design = design }
            if let design = appModel.playerTwoDesign { second.design = design }
            secondBench.selectedProfile = appModel.selectedProfile
            secondBench.selectedBlueprint = appModel.selectedBlueprint
            secondBench.selectedDesign = second.design
            // Pick a distinct starter for the second bench only when it
            // has no driver yet. Either player may still pick any racer.
            secondBench.selectedDriver = appModel.playerTwoDesign?.driver
                ?? DriverProfile.presets.first { $0.name != appModel.raceDriver.name }
        }
        .racePreview(isPresented: $racing,
                     designs: [appModel.stampedRaceDesign(car: first.design),
                               secondBench.stampedRaceDesign(car: second.design)],
                     blueprint: appModel.raceBlueprint,
                     config: MatchConfig(mode: .twoPlayer))
    }
}
#endif
