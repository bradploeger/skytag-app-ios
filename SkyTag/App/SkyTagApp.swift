import AVFoundation
import SwiftUI

@main
struct SkyTagApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var location = LocationTracker()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, location: location)
                .environment(\.pfd, PfdPalettes.byId(model.settings.paletteId))
                .preferredColorScheme(.dark)
        }
    }
}

/// Shows the introduction until location is allowed, then the spotter view.
@MainActor
struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var location: LocationTracker
    @State private var cameraGranted = CameraController.authorized

    var body: some View {
        Group {
            if location.authorized {
                SpotterView(model: model, location: location, cameraGranted: $cameraGranted)
            } else {
                IntroView(denied: location.status == .denied || location.status == .restricted) {
                    location.requestPermission()
                    if CameraController.undetermined {
                        CameraController.requestAccess { ok in cameraGranted = ok }
                    }
                }
            }
        }
        .statusBarHidden(location.authorized)
    }
}
