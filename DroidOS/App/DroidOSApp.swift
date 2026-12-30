import SwiftUI

@main
struct DroidOSApp: App {
    @StateObject private var store = DeviceStore.shared
    @StateObject private var downloads = DownloadManager.shared
    @StateObject private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(downloads)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .tint(Theme.green)
        }
    }
}

/// Which tab is showing, and the device that is running full screen.
@MainActor
final class AppRouter: ObservableObject {
    enum Tab: Hashable { case library, devices, importImage }
    @Published var tab: Tab = .library
    @Published var running: AndroidDevice?
    /// Fast or slow mode, checked again each time DroidOS comes to the front,
    /// because a JIT tool such as StikDebug can turn JIT on while the app is open.
    @Published private(set) var engineMode: EngineMode = EngineMode.current()

    func refreshEngineMode() { engineMode = EngineMode.current() }
}

struct RootView: View {
    @EnvironmentObject var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.tab) {
            NavigationStack { LibraryView() }
                .tabItem { Label("Library", systemImage: "square.grid.2x2") }
                .tag(AppRouter.Tab.library)
            NavigationStack { DevicesView() }
                .tabItem { Label("Devices", systemImage: "iphone") }
                .tag(AppRouter.Tab.devices)
            NavigationStack { ImportView() }
                .tabItem { Label("Import", systemImage: "square.and.arrow.down") }
                .tag(AppRouter.Tab.importImage)
        }
        .fullScreenCover(item: $router.running) { device in
            RunningView(device: device)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { router.refreshEngineMode() }
        }
    }
}
