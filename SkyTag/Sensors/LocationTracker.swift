import CoreLocation
import Foundation

/// The user's position, held in memory only. Never written to storage, never logged, never sent
/// anywhere: the network code only ever sees a CoarseCell.
struct UserPosition: Equatable {
    var lat: Double
    var lon: Double
    /// Height above the WGS84 ellipsoid, metres (0 when the fix has no altitude).
    var heightM: Double
    var hasAltitude: Bool
    var accuracyM: Double?
    /// Ellipsoid height minus sea-level height at this spot, metres.
    var geoidSepM: Double
    /// Ground speed from GPS, m/s, when the fix has one (used to recognise the aircraft you're riding in).
    var speedMps: Double? = nil
}

/// Wraps CLLocationManager: permission, precise/approximate status and position updates.
final class LocationTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager: CLLocationManager
    private var lastAltitude: (ellipsoid: Double, msl: Double)?
    var onUpdate: ((UserPosition) -> Void)?

    @Published private(set) var status: CLAuthorizationStatus
    @Published private(set) var precise: Bool

    override init() {
        let m = CLLocationManager()
        manager = m
        status = m.authorizationStatus
        precise = m.accuracyAuthorization == .fullAccuracy
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.activityType = .other
        manager.pausesLocationUpdatesAutomatically = false
    }

    var authorized: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        guard authorized else { return }
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        lastAltitude = nil
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        status = m.authorizationStatus
        precise = m.accuracyAuthorization == .fullAccuracy
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0 else { return }
        // Network fixes often lack altitude; keep the last GPS altitude rather than dropping to 0.
        if loc.verticalAccuracy > 0 {
            lastAltitude = (loc.ellipsoidalAltitude, loc.altitude)
        }
        let alt = lastAltitude
        onUpdate?(UserPosition(
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            heightM: alt?.ellipsoid ?? 0,
            hasAltitude: alt != nil,
            accuracyM: loc.horizontalAccuracy,
            geoidSepM: alt.map { $0.ellipsoid - $0.msl } ?? 0,
            speedMps: loc.speed >= 0 ? loc.speed : nil
        ))
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}
