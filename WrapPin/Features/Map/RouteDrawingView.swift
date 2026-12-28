import SwiftUI
import MapKit

/// Keep the draft isolated until Done. Map taps and pans never add points.
struct RouteDrawingView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition
    @State private var path: [RouteWaypoint]
    @State private var undo: [[RouteWaypoint]] = []
    @State private var stroke: [CGPoint] = []
    @State private var drawing = true
    @State private var limitReached = false
    @State private var snap = true
    let save: ([RouteWaypoint]) -> Void

    init(camera: MapCameraPosition, seed: [RouteWaypoint], save: @escaping ([RouteWaypoint]) -> Void) {
        _camera = State(initialValue: camera)
        _path = State(initialValue: seed)
        self.save = save
    }

    private var route: SimulationRoute? {
        try? SimulationRoute(coordinates: path.map(\.coordinate), name: "")
    }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $camera, interactionModes: drawing ? [] : [.pan, .zoom]) {
                    if let route { MapPolyline(route.polyline).stroke(.blue, lineWidth: 4) }
                    if let start = path.first {
                        Marker("Route Start", coordinate: start.coordinate).tint(.green)
                    }
                    if let end = path.last, path.count > 1 {
                        Marker("End", coordinate: end.coordinate).tint(.orange)
                    }
                }
                .overlay {
                    if drawing {
                        Canvas { context, _ in
                            var line = Path()
                            if let last = path.last, let p = proxy.convert(last.coordinate, to: .local) {
                                line.move(to: p)
                            }
                            for point in stroke {
                                if line.isEmpty { line.move(to: point) } else { line.addLine(to: point) }
                            }
                            context.stroke(line, with: .color(.orange), lineWidth: 4)
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 3).onChanged { value in
                            if stroke.isEmpty { stroke.append(value.startLocation) }
                            if let p = stroke.last, stroke.count < GPXRouteParser.maximumPointCount,
                               hypot(p.x - value.location.x, p.y - value.location.y) >= 5 {
                                stroke.append(value.location)
                            }
                        }.onEnded { value in
                            stroke.append(value.location)
                            commit(using: proxy)
                            stroke.removeAll()
                        })
                    }
                }
            }
            .navigationTitle("Draw route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save(path); dismiss() }.disabled(route == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Picker("Map interaction", selection: $drawing) {
                        Text("Draw").tag(true)
                        Text("Move map").tag(false)
                    }.pickerStyle(.segmented)
                    if limitReached { Text(GPXRouteError.tooLarge.localizedDescription).foregroundStyle(.red) }
                    Text("Continue from the end or clear to draw a new route.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("Snap to start when drawing nearby", isOn: $snap)
                    HStack {
                        Button("Undo stroke") { if let prior = undo.popLast() { path = prior; limitReached = false } }
                            .disabled(undo.isEmpty)
                        Button("Redraw", role: .destructive) { replace(with: []) }.disabled(path.isEmpty)
                        Spacer()
                        if let route {
                            Text(Measurement(value: route.distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated))
                                .monospacedDigit()
                        }
                    }.buttonStyle(.bordered)
                }.font(.subheadline).padding().background(.regularMaterial)
            }
        }
    }

    private func commit(using proxy: MapProxy) {
        var result = path
        for point in stroke {
            guard let c = proxy.convert(point, from: .local), CLLocationCoordinate2DIsValid(c) else { continue }
            if let last = result.last, MKMapPoint(last.coordinate).distance(to: MKMapPoint(c)) < 0.5 { continue }
            guard result.count < GPXRouteParser.maximumPointCount else { limitReached = true; return }
            result.append(RouteWaypoint(coordinate: c))
        }
        guard result.count > path.count else { return }
        if snap, result.count >= 4, let first = result.first, let last = result.last,
           let a = proxy.convert(first.coordinate, to: .local), let b = stroke.last,
           hypot(a.x - b.x, a.y - b.y) <= 16,
           MKMapPoint(first.coordinate).distance(to: MKMapPoint(last.coordinate)) <= 25 {
            result[result.count - 1] = RouteWaypoint(coordinate: first.coordinate)
        }
        replace(with: result)
    }

    private func replace(with next: [RouteWaypoint]) {
        if undo.count >= 12 { undo.removeFirst() }
        undo.append(path)
        path = next
        limitReached = false
    }
}
