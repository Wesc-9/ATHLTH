import MapKit
import SwiftUI

/// Where the runner is, where the route goes, and what to do next.
/// The map follows the runner with the running direction up.
struct WatchRunNavigationPage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    let isSelected: Bool
    @State private var position: MapCameraPosition = .automatic
    @State private var camera: ATHLTHRouteCamera.View?

    var body: some View {
        GeometryReader { viewport in
            let window = workout.routeNavigationWindow
            VStack(spacing: 0) {
                WatchRouteCueLabel(large: true)
                    // The system clock stays readable in the top right corner.
                    .padding(.trailing, 58)
                    .padding(.leading, 12)
                    .padding(.top, 8)
                    .frame(height: 58)
                map(window)
                WatchRouteStatusBar()
                    .padding(.horizontal, 14)
                    .frame(height: 36)
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(WatchLiveTheme.canvas.ignoresSafeArea())
        .onAppear { follow(force: true) }
        .onChange(of: isSelected) { _, selected in if selected { follow(force: true) } }
        .onChange(of: workout.routeNavigationRevision) { _, _ in follow(force: false) }
        .onChange(of: workout.plannedRoute?.id) { _, _ in
            camera = nil
            position = .automatic
            follow(force: true)
        }
        .accessibilityIdentifier("athlth-watch-navigation-page")
    }

    private func map(_ window: ATHLTHRouteWindow) -> some View {
        Map(position: $position, interactionModes: []) {
            WatchRouteLines(passed: window.passed, ahead: window.ahead)
            if let user = workout.routeNavigationCoordinate, workout.isOffPlannedRoute, let target = window.ahead.first {
                // The shortest way back to the route.
                MapPolyline(coordinates: [user, target])
                    .stroke(WatchLiveTheme.warning, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 7]))
            }
            if let finish = window.finish {
                Annotation("", coordinate: finish) { WatchRouteFinishMark() }
            }
            if let ghost = workout.ghostMapCoordinate {
                Annotation("", coordinate: ghost) { WatchGhostDot() }
            }
            if let user = workout.routeNavigationCoordinate {
                Annotation("", coordinate: user) { WatchRunnerDot(size: 22) }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 4)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Map of the route ahead", norwegian: "Kart over ruten videre"))
    }

    private func follow(force: Bool) {
        // A page that is not visible never moves the map.
        guard isSelected || force, let user = workout.routeNavigationCoordinate else { return }
        let next = ATHLTHRouteCamera.next(
            user: user, courseDegrees: workout.routeNavigationCourseDegrees,
            routeBearing: workout.routeNavigationWindow.bearing,
            turnDistanceMeters: workout.routeNavigationCue?.distanceMeters,
            previous: camera)
        guard let view = next ?? (force ? camera : nil) else { return }
        camera = view
        position = .camera(MapCamera(centerCoordinate: view.center, distance: view.distance, heading: view.heading))
    }
}

/// The whole route: what is done, what is left and where the runner is.
/// Without a planned route it shows the track recorded so far.
struct WatchRunRoutePage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    let isSelected: Bool
    @State private var position: MapCameraPosition = .automatic
    @State private var framedPoints = 0

    private var runner: CLLocationCoordinate2D? {
        workout.routeNavigationCoordinate ?? workout.routePoints.last.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    private var track: [CLLocationCoordinate2D] {
        thinned(workout.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
    }

    var body: some View {
        let planned = workout.plannedRouteCoordinates
        let track = self.track
        GeometryReader { viewport in
            VStack(spacing: 0) {
                Text(workout.plannedRoute?.title ?? ATHLTHLocalization.choose(english: "Your run", norwegian: "Løpet ditt"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WatchLiveTheme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 58)
                    .padding(.leading, 14)
                    .padding(.top, 10)
                    .frame(height: 46)
                if planned.count >= 2 || track.count >= 2 {
                    map(planned: planned, track: track)
                } else {
                    Label(ATHLTHLocalization.choose(english: "Waiting for GPS", norwegian: "Venter på GPS"), systemImage: "location")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WatchLiveTheme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 6) {
                    Label(String(format: "%.2f km", max(workout.distanceMeters, 0) / 1_000), systemImage: "figure.run")
                    Spacer(minLength: 4)
                    if planned.count >= 2, let progress = workout.routeProgressPercent, progress.isFinite {
                        Text(String(format: "%.0f %%", progress)).foregroundStyle(WatchLiveTheme.accent)
                    }
                }
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(WatchLiveTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 14)
                .frame(height: 36)
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(WatchLiveTheme.canvas.ignoresSafeArea())
        .onAppear { frame() }
        .onChange(of: isSelected) { _, selected in if selected { frame() } }
        .onChange(of: workout.plannedRoute?.id) { _, _ in frame() }
        .onChange(of: workout.routePoints.count) { _, count in
            // New ground can leave the picture; a few points cannot.
            if isSelected, abs(count - framedPoints) >= 12 { frame() }
        }
        .accessibilityIdentifier("athlth-watch-route-page")
    }

    private func map(planned: [CLLocationCoordinate2D], track: [CLLocationCoordinate2D]) -> some View {
        let done = min(max(workout.routeNavigationNearestPointIndex ?? 0, 0), max(planned.count - 1, 0))
        return Map(position: $position, interactionModes: []) {
            if planned.count >= 2 {
                WatchRouteLines(passed: thinned(Array(planned[0...done])), ahead: thinned(Array(planned[done...])))
                if let start = planned.first {
                    Annotation("", coordinate: start) {
                        Circle().fill(.white).frame(width: 9, height: 9).overlay { Circle().stroke(.black, lineWidth: 2) }
                    }
                }
                if let finish = planned.last { Annotation("", coordinate: finish) { WatchRouteFinishMark() } }
            } else if track.count >= 2 {
                WatchRouteLines(passed: [], ahead: track)
            }
            if let ghost = workout.ghostMapCoordinate { Annotation("", coordinate: ghost) { WatchGhostDot() } }
            if let runner = self.runner { Annotation("", coordinate: runner) { WatchRunnerDot(size: 20) } }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 4)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Map of the whole route", norwegian: "Kart over hele ruten"))
    }

    private func thinned(_ points: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard points.count > 200, let last = points.last else { return points }
        let step = points.count / 200 + 1
        return stride(from: 0, to: points.count, by: step).map { points[$0] } + [last]
    }

    private func frame() {
        framedPoints = workout.routePoints.count
        let planned = workout.plannedRouteCoordinates
        let points = (planned.count >= 2 ? planned : track) + [runner].compactMap { $0 }
        guard let minLatitude = points.map(\.latitude).min(), let maxLatitude = points.map(\.latitude).max(),
              let minLongitude = points.map(\.longitude).min(), let maxLongitude = points.map(\.longitude).max() else { return }
        position = .region(MKCoordinateRegion(
            center: .init(latitude: (minLatitude + maxLatitude) / 2, longitude: (minLongitude + maxLongitude) / 2),
            span: .init(latitudeDelta: max((maxLatitude - minLatitude) * 1.35, 0.003),
                        longitudeDelta: max((maxLongitude - minLongitude) * 1.35, 0.003))))
    }
}

/// Bright line with a dark edge, readable on every part of the dark map.
private struct WatchRouteLines: MapContent {
    let passed: [CLLocationCoordinate2D]
    let ahead: [CLLocationCoordinate2D]

    var body: some MapContent {
        if passed.count >= 2 {
            MapPolyline(coordinates: passed)
                .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        if ahead.count >= 2 {
            MapPolyline(coordinates: ahead)
                .stroke(Color.black.opacity(0.75), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: ahead)
                .stroke(WatchLiveTheme.route, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Me: a black dot with a white ring, on every map and in Ghost Race.
struct WatchRunnerDot: View {
    var size: CGFloat = 20

    var body: some View {
        Circle().fill(.black)
            .overlay { Circle().strokeBorder(.white, lineWidth: max(size * 0.2, 2)) }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.7), radius: size * 0.1)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "You", norwegian: "Du"))
    }
}

private struct WatchGhostDot: View {
    var body: some View {
        Circle().fill(WatchGhostDuelPage.ice)
            .overlay { Circle().strokeBorder(.black.opacity(0.75), lineWidth: 2) }
            .frame(width: 17, height: 17)
            .accessibilityLabel("Ghost")
    }
}

private struct WatchRouteFinishMark: View {
    var body: some View {
        Image(systemName: "flag.checkered")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 22, height: 22)
            .background(.white, in: Circle())
            .overlay { Circle().stroke(.black, lineWidth: 1.5) }
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Finish", norwegian: "Mål"))
    }
}

/// The next instruction in two short lines.
struct WatchRouteCueLabel: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    let large: Bool

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var cue: (symbol: String, title: String, detail: String, warning: Bool) {
        if workout.isWaitingForRouteStart {
            return ("figure.run", tr("Route starts later", "Ruten starter senere"), tr("After the warm-up", "Etter oppvarmingen"), false)
        }
        guard workout.routeNavigationCoordinate != nil else {
            return ("location.slash", tr("Waiting for GPS", "Venter på GPS"), tr("Route is ready", "Ruten er klar"), false)
        }
        if workout.isNearVerifiedRouteFinish {
            return ("flag.checkered", tr("Finish", "Mål"), distance(workout.routeRemainingMeters ?? 0), false)
        }
        guard let next = workout.routeNavigationCue else {
            return ("arrow.up", tr("Follow the route", "Følg ruten"), tr("Straight ahead", "Rett fram"), false)
        }
        let side: String
        switch next.direction {
        case .left: side = tr("to the left", "mot venstre")
        case .right: side = tr("to the right", "mot høyre")
        case .ahead: side = tr("straight ahead", "rett fram")
        case .behind: side = tr("behind you", "bak deg")
        }
        if next.offRoute {
            return (next.symbol, tr("Back to route", "Til ruten"), distance(next.distanceMeters) + " " + side, true)
        }
        return (next.symbol, distance(next.distanceMeters), side, false)
    }

    private func distance(_ meters: Double) -> String {
        guard meters.isFinite else { return "—" }
        if meters >= 1_000 { return String(format: "%.1f km", meters / 1_000) }
        return "\(Int((max(meters, 0) / 10).rounded()) * 10) m"
    }

    var body: some View {
        let cue = self.cue
        let tint = cue.warning ? WatchLiveTheme.warning : WatchLiveTheme.route
        HStack(spacing: large ? 8 : 6) {
            Image(systemName: cue.symbol)
                .font(.system(size: large ? 28 : 15, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: large ? 32 : 18)
                .accessibilityHidden(true)
            if large {
                VStack(alignment: .leading, spacing: 0) {
                    Text(cue.title).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(cue.detail).font(.system(size: 12, weight: .semibold)).foregroundStyle(WatchLiveTheme.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            } else {
                Text(cue.title + " · " + cue.detail)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(WatchLiveTheme.textPrimary)
        .accessibilityElement(children: .combine)
    }
}

private struct WatchRouteStatusBar: View {
    @EnvironmentObject private var workout: WatchWorkoutManager

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var status: (text: String, color: Color) {
        if workout.automaticPauseActive { return (tr("AUTO PAUSE", "AUTOPAUSE"), WatchLiveTheme.warning) }
        if workout.state == .paused { return (tr("PAUSED", "PAUSE"), WatchLiveTheme.warning) }
        if workout.isRouteNavigationStale { return (tr("Weak GPS", "Svak GPS"), WatchLiveTheme.warning) }
        // In a Ghost Race the gap is the most important number on the map.
        if !workout.isOffPlannedRoute, let gap = workout.ghostDuel?.gapSeconds, gap.isFinite {
            let seconds = Int(abs(gap).rounded())
            if seconds == 0 { return (tr("Level", "Likt"), WatchLiveTheme.textPrimary) }
            return gap > 0 ? (tr("\(seconds) s ahead", "\(seconds) s foran"), WatchGhostDuelPage.gold)
                : (tr("\(seconds) s behind", "\(seconds) s bak"), WatchGhostDuelPage.ice)
        }
        guard let meters = workout.routeDeviationMeters, meters.isFinite else { return ("", WatchLiveTheme.textSecondary) }
        if workout.isOffPlannedRoute {
            return (tr("\(Int(meters.rounded())) m off", "\(Int(meters.rounded())) m utenfor"), WatchLiveTheme.warning)
        }
        return (tr("On route", "På ruten"), WatchLiveTheme.positive)
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(workout.routeRemainingMeters.map { String(format: "%.1f km", max($0, 0) / 1_000) } ?? "—")
                .foregroundStyle(WatchLiveTheme.textPrimary)
            Spacer(minLength: 4)
            Text(status.text).foregroundStyle(status.color)
        }
        .font(.system(size: 18, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// Shown after the screenshot buttons are pressed. Nothing is paused until
/// the athlete taps here or presses both buttons again.
struct WatchSystemPausePrompt: View {
    @EnvironmentObject private var workout: WatchWorkoutManager

    var body: some View {
        if workout.systemPausePromptVisible {
            Button { workout.confirmSystemPauseRequest() } label: {
                HStack(spacing: 8) {
                    Image(systemName: workout.state == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 16, weight: .bold))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(workout.state == .paused
                            ? ATHLTHLocalization.choose(english: "Resume?", norwegian: "Fortsette?")
                            : ATHLTHLocalization.choose(english: "Pause?", norwegian: "Ta pause?"))
                            .font(.system(size: 14, weight: .bold))
                        Text(ATHLTHLocalization.choose(english: "Tap or press both again", norwegian: "Trykk, eller begge knappene igjen"))
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(WatchLiveTheme.liveAction, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
            .accessibilityIdentifier("athlth-watch-system-pause-prompt")
        }
    }
}
