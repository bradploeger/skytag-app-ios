import Foundation
import SwiftUI

enum TrafficStatus: Equatable {
    case waitingForLocation, loading, live, error
    /// The feed's daily quota is used up; polling is paused until `pausedUntil`.
    case paused
}

/// App state: the user's position (memory only), traffic, feed status and saved settings.
@MainActor
final class AppModel: ObservableObject {
    private let client = AdsbClient(authSecretHex: RequestAuth.builtInSecretHex)
    private let store = SettingsStore()

    @Published private(set) var user: UserPosition?
    @Published private(set) var traffic: [Aircraft] = []
    @Published private(set) var status: TrafficStatus = .waitingForLocation
    @Published private(set) var lastUpdate: Date = .distantPast
    @Published private(set) var pausedUntil: Date = .distantPast
    @Published var selectedHex: String?

    /// True once saved settings have been read (or found missing), so launch-time prompts see them.
    @Published private(set) var settingsLoaded = false
    /// Whether the "sight the sun or moon?" prompt has already been dealt with this launch.
    var launchSightPromptDone = false

    @Published private var current = Settings()
    private var saveTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    /// Display settings and calibration. Saved on the phone (a moment after the last change, so a slider
    /// drag is written once) and loaded again on the next launch.
    var settings: Settings {
        get { current }
        set {
            current = newValue.sanitized()
            saveTask?.cancel()
            let snapshot = current
            let store = self.store
            saveTask = Task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if Task.isCancelled { return }
                try? store.save(snapshot)
            }
        }
    }

    init() {
        DispatchQueue.global(qos: .utility).async { Names.preload() }
        if let saved = store.load() { current = saved }
        settingsLoaded = true
    }

    /// Back to the defaults, and forget the saved copy.
    func resetSettings() {
        saveTask?.cancel()
        current = Settings()
        store.clear()
    }

    func onLocation(_ p: UserPosition) {
        user = p
    }

    /// Called when the app leaves the screen: forget the position as well.
    func forgetLocation() {
        user = nil
    }

    /// Polls only while the app is on screen.
    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let wait = await self.pollOnce()
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// One poll; returns how long to wait before the next, seconds.
    private func pollOnce() async -> Double {
        guard let u = user, let cell = CoarseLocation.of(lat: u.lat, lon: u.lon) else {
            status = .waitingForLocation
            return 0.5
        }
        if traffic.isEmpty && status != .error { status = .loading }
        do {
            traffic = try await client.fetch(cell)
            lastUpdate = Date()
            status = .live
            return Self.pollS
        } catch AdsbClient.FetchError.retryLater(let seconds) {
            // Respect the service's Retry-After (checking again at least every 5 minutes).
            let wait = min(max(Double(seconds), Self.errorRetryS), Self.maxPauseS)
            pausedUntil = Date().addingTimeInterval(wait)
            status = .paused
            return wait
        } catch is CancellationError {
            return 0
        } catch {
            status = .error
            return Self.errorRetryS
        }
    }

    /// 10 s: the server caches each area briefly, and forecast paths keep markers moving in between.
    static let pollS = 10.0
    static let errorRetryS = 15.0
    static let maxPauseS = 300.0
}
