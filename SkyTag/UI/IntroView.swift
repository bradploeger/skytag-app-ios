import SwiftUI
import UIKit

/// First screen: what the app does, what it does with your data, and the permission request.
struct IntroView: View {
    @Environment(\.pfd) private var c
    @Environment(\.openURL) private var openURL
    /// True once location was refused, so the request can only be changed in Settings.
    let denied: Bool
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Spacer(minLength: 24)
                Text("Point your phone at a plane").font(.system(size: 28, weight: .semibold)).foregroundColor(.white)
                Text("SkyTag labels aircraft in the camera view using data from the Arkturis aircraft position forecaster, which gathers positions and flight plans from several public sources, including adsb.lol. Tap any label for the flight, aircraft type, altitude and speed.")
                    .font(.body).foregroundColor(.white)
                Text("Your privacy").font(.headline).foregroundColor(c.target)
                Text("""
                • Your exact location never leaves this phone. It's used here to aim the labels.
                • To fetch nearby traffic, the app sends only a rough area, rounded to 0.1° (about 11 km).
                • Each request carries a time-based code (TOTP) that proves it comes from SkyTag. It's the same for every copy of the app, so it can't identify you.
                • No account, no history, no analytics, no ads, no tracking. Only your display settings and compass calibration are saved, on this phone.
                • The camera is only shown on screen. Nothing is recorded.
                """)
                .font(.subheadline).foregroundColor(.white)
                Text("The app needs location to work. Camera is optional: without it, labels appear on a dark sky.")
                    .font(.subheadline).foregroundColor(.white.opacity(0.7))
                if denied {
                    Text("Location wasn't allowed. iOS only lets you change that in Settings.")
                        .font(.footnote).foregroundColor(c.advisory)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                } else {
                    Button(action: onContinue) {
                        Text("Continue").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(c.target)
                    .foregroundColor(.black)
                }
            }
            .padding(24)
        }
        .background(Color.black.ignoresSafeArea())
    }
}
