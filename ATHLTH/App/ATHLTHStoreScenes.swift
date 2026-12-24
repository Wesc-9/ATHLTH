#if targetEnvironment(simulator)
import MapKit
import SwiftUI
import UIKit

/// The real app screens used in the App Store video, opened one at a time in
/// the simulator with `--athlth-store-scene=<name>`. See ATHLTHStoreDemo.
enum ATHLTHStoreScene: String {
    case run, ghost, share, compete, library, plan

    /// The pages of the plan wizard, and the finished plan.
    enum PlanPage: String { case goal, chosen, basics, week, ready }

    static let planPage: PlanPage? = requested == .plan
        ? value("--athlth-store-plan=").flatMap(PlanPage.init(rawValue:)) : nil
    /// A new plan is made in an account that has none.
    static let startsWithoutPlan = planPage != nil && planPage != .ready

    static let requested: ATHLTHStoreScene? = ATHLTHStoreDemo.isActive
        ? value("--athlth-store-scene=").flatMap(ATHLTHStoreScene.init(rawValue:)) : nil
    /// How far the page glides, in points. Nil keeps the page still.
    static let scrollDistance: Double? = ATHLTHStoreDemo.isActive
        ? value("--athlth-store-scroll=").flatMap(Double.init) : nil

    private static func value(_ prefix: String) -> String? {
        ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
}

struct ATHLTHStoreSceneView: View {
    let scene: ATHLTHStoreScene
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @State private var route: [CLLocation] = []

    var body: some View {
        Group {
            switch scene {
            case .library:
                NavigationStack { ExerciseLibraryView(source: .library) }
            case .plan:
                if ATHLTHStoreScene.planPage == .ready {
                    ATHLTHTrainView(navigationRequest: .constant(.plan), isActive: true)
                } else {
                    ATHLTHTrainProgramComposerView()
                }
            case .compete:
                ATHLTHCompetitionCreationView(initialActivity: .running, advanced: true, choosesActivityInRules: true)
            case .run, .ghost:
                if route.isEmpty { ProgressView() } else { IPhoneWorkoutView() }
            case .share:
                if route.isEmpty { ProgressView() } else {
                    ATHLTHWorkoutShareComposer(payload: ATHLTHStoreDemo.sharePayload(route))
                }
            }
        }
        .task {
            guard [.run, .ghost, .share].contains(scene), route.isEmpty else { return }
            let found = await ATHLTHStoreDemoRoute.load()
            if scene != .share {
                if scene == .ghost, let reference = ATHLTHStoreDemoRoute.reference(found) {
                    try? ghostRace.prepare(reference: reference)
                }
                phone.startStoreDemo(route: found, ghost: scene == .ghost)
            }
            route = found
        }
    }
}

/// A loop on public roads and paths at Bygdøy in Oslo, found by Apple Maps.
@MainActor
enum ATHLTHStoreDemoRoute {
    private static let stops = [(59.9105, 10.6846), (59.8957, 10.6757), (59.9035, 10.6985), (59.9105, 10.6846)]
        .map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
    static let secondsPerKilometer = 318.0

    static func load() async -> [CLLocation] {
        var path: [CLLocationCoordinate2D] = []
        for (from, to) in zip(stops, stops.dropFirst()) {
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
            request.transportType = .walking
            if let line = try? await MKDirections(request: request).calculate().routes.first?.polyline {
                var part = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: line.pointCount)
                line.getCoordinates(&part, range: NSRange(location: 0, length: line.pointCount))
                path += part
            } else {
                path += [from, to]
            }
        }
        return even(path)
    }

    /// One position for every ten metres, with a pace that changes a little.
    private static func even(_ path: [CLLocationCoordinate2D]) -> [CLLocation] {
        let start = Date().addingTimeInterval(-3_600)
        var result: [CLLocation] = []
        var seconds = 0.0, rest = 0.0, metres = 0.0
        for (from, to) in zip(path, path.dropFirst()) {
            let a = CLLocation(latitude: from.latitude, longitude: from.longitude)
            let length = a.distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
            guard length > 0.5 else { continue }
            var along = rest
            while along < length {
                let share = along / length
                result.append(CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: from.latitude + (to.latitude - from.latitude) * share,
                                                       longitude: from.longitude + (to.longitude - from.longitude) * share),
                    altitude: 18 + 14 * sin(metres / 900) + 5 * sin(metres / 310), horizontalAccuracy: 5, verticalAccuracy: 4,
                    timestamp: start.addingTimeInterval(seconds)))
                metres += 10
                seconds += 10 * (secondsPerKilometer + 34 * sin(metres / 700)) / 1_000
                along += 10
            }
            rest = along - length
        }
        return result
    }

    static func reference(_ route: [CLLocation]) -> GhostRaceReference? {
        guard let first = route.first, let last = route.last else { return nil }
        let points = route.enumerated().map { index, location in
            GhostRacePoint(id: index, latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                           altitude: location.altitude, elapsedTime: location.timestamp.timeIntervalSince(first.timestamp),
                           cumulativeMeters: Double(index) * 10)
        }
        return GhostRaceReference(id: ATHLTHStoreDemo.id(8000), sourceWorkoutID: ATHLTHStoreDemo.id(8001), title: "Jonas",
                                  startedAt: first.timestamp, durationSeconds: last.timestamp.timeIntervalSince(first.timestamp),
                                  distanceMeters: Double(points.count - 1) * 10, points: points)
    }
}

/// Glides the page in front slowly down, the way a thumb would.
@MainActor
final class ATHLTHStoreDemoScroller: NSObject {
    static let shared = ATHLTHStoreDemoScroller()
    private weak var scroll: UIScrollView?
    private var link: CADisplayLink?
    private var started: CFTimeInterval = 0
    private var origin: CGFloat = 0
    private var distance: CGFloat = 0
    /// Ten times slower than in the finished clip. A hitch in the simulator
    /// is then shorter than one picture and cannot be seen.
    private let seconds: CFTimeInterval = 60

    /// The recording starts well before this, so the whole movement is caught.
    func run(_ distance: Double) async {
        try? await Task.sleep(for: .seconds(18))
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let window, let page = Self.pages(in: window)
            .filter({ $0.contentSize.height > $0.bounds.height + 20 && $0.bounds.height > window.bounds.height * 0.5 && !$0.isHidden })
            .max(by: { $0.bounds.height < $1.bounds.height }) else { return }
        scroll = page
        origin = page.contentOffset.y
        let room = page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height - origin
        self.distance = min(CGFloat(distance), max(0, room))
        started = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private static func pages(in view: UIView) -> [UIScrollView] {
        view.subviews.flatMap { child in ((child as? UIScrollView).map { [$0] } ?? []) + pages(in: child) }
    }

    @objc private func step() {
        guard let scroll else { link?.invalidate(); return }
        let time = min(max((CACurrentMediaTime() - started) / seconds, 0), 1)
        let eased = time * time * time * (time * (6 * time - 15) + 10)
        scroll.contentOffset.y = origin + distance * eased
        if time >= 1 { link?.invalidate(); link = nil }
    }
}
#endif
