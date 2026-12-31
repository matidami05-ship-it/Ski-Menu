import Foundation
import CoreLocation
import MapKit

struct Place: Identifiable, Hashable {
    var id: String { "\(name)|\(latitude)|\(longitude)" }
    var name = ""
    var address = ""
    var city = ""
    var phone = ""
    var website = ""
    var latitude = 0.0
    var longitude = 0.0
    var distance: Double?

    init(name: String) { self.name = name }

    init(item: MKMapItem, from here: CLLocation?) {
        let mark = item.placemark
        name = item.name ?? "Restaurant"
        address = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        city = [mark.locality, mark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
        phone = item.phoneNumber ?? ""
        website = item.url?.absoluteString ?? ""
        latitude = mark.coordinate.latitude
        longitude = mark.coordinate.longitude
        if let here { distance = here.distance(from: CLLocation(latitude: latitude, longitude: longitude)) }
    }

    var distanceText: String {
        guard let distance else { return "" }
        return Measurement(value: distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }
}

/// Finds the restaurant you're in, and searches for others, with Apple Maps.
@MainActor
final class PlaceFinder: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var nearby: [Place] = []
    @Published private(set) var results: [Place] = []
    @Published private(set) var searching = false
    @Published private(set) var lookingNearby = false
    @Published private(set) var denied = false
    @Published private(set) var searchFailed = false

    private let manager = CLLocationManager()
    private var here: CLLocation?
    private var searchTask: Task<Void, Never>?

    private static let food: [MKPointOfInterestCategory] = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// The place close enough that you're probably sitting in it.
    var current: Place? {
        guard let first = nearby.first, let distance = first.distance, distance < 75 else { return nil }
        return first
    }

    func locate() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: denied = true
        default:
            denied = false
            if nearby.isEmpty { lookingNearby = true }
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in if status != .notDetermined { self.locate() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.here = last
            await self.loadNearby(last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.lookingNearby = false }
    }

    private func loadNearby(_ location: CLLocation) async {
        var found: [Place] = []
        for radius in [300.0, 2000.0, 12000.0] {
            let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: radius)
            request.pointOfInterestFilter = MKPointOfInterestFilter(including: Self.food)
            if let response = try? await MKLocalSearch(request: request).start() {
                found = response.mapItems.map { Place(item: $0, from: location) }
            }
            if found.count >= 6 { break }
        }
        nearby = Array(found.sorted { ($0.distance ?? 0) < ($1.distance ?? 0) }.prefix(15))
        lookingNearby = false
    }

    func search(_ text: String) {
        searchTask?.cancel()
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            results = []
            searching = false
            searchFailed = false
            return
        }
        searching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            var places: [Place] = []
            var failed = false
            for filter in [MKPointOfInterestFilter(including: Self.food + [.hotel]), MKPointOfInterestFilter.includingAll] {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.resultTypes = .pointOfInterest
                request.pointOfInterestFilter = filter
                if let here { request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000) }
                do {
                    let response = try await MKLocalSearch(request: request).start()
                    places = response.mapItems.map { Place(item: $0, from: here) }
                    failed = false
                } catch {
                    failed = (error as? MKError)?.code != .placemarkNotFound
                }
                guard !Task.isCancelled else { return }
                if !places.isEmpty { break }
            }
            results = places
            searchFailed = failed
            searching = false
        }
    }
}
