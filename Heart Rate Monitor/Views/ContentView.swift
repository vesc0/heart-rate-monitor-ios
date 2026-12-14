import SwiftUI

struct ContentView: View {
    @StateObject private var vm = HeartRateViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            MeasurementView(vm: vm)
                .tabItem {
                    Label("Measure", systemImage: "heart.fill")
                }

            HistoryView(vm: vm)
                .tabItem {
                    Label("Stats", systemImage: "list.bullet")
                }

            SettingsView(vm: vm)
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { vm.loadHistoryIfNeeded() }
        }
        .alert("Measurement History", isPresented: Binding(
            get: { vm.historyError != nil },
            set: { if !$0 { vm.historyError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.historyError ?? "")
        }
    }
}

#Preview {
    ContentView()
}

