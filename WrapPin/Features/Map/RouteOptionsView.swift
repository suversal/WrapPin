import SwiftUI
import UniformTypeIdentifiers

private struct GPXDocument: FileDocument {
    static var type: UTType { UTType(filenameExtension: "gpx") ?? .xml }
    static var readableContentTypes: [UTType] { [type] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let content = configuration.file.regularFileContents else { throw GPXRouteError.invalidFile }
        data = content
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct RouteOptionsView: View {
    @Bindable var simulation: WalkingSimulationController
    @Environment(\.dismiss) private var dismiss
    @State private var document: GPXDocument?
    @State private var exporting = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Start position") {
                        Text(simulation.startFraction, format: .percent.precision(.fractionLength(0)))
                        Text(Measurement(value: simulation.initialDistance, unit: UnitLength.meters),
                             format: .measurement(width: .abbreviated))
                    }
                    Slider(value: $simulation.startFraction, in: 0...0.99, step: 0.01)
                        .accessibilityLabel("Start position")
                }.disabled(simulation.locksDestination)
                Section {
                    Toggle("Slow down for turns", isOn: $simulation.slowsForTurns)
                    Toggle("Smooth acceleration and braking", isOn: $simulation.smoothSpeed)
                }
                Section {
                    Picker("Route playback", selection: $simulation.playback) {
                        ForEach(WalkingSimulationController.Playback.allCases, id: \.self) { mode in
                            if mode != .circuit || simulation.isClosedRoute {
                                Text(mode.title).tag(mode)
                            }
                        }
                    }
                    .pickerStyle(.inline)
                    .disabled(simulation.locksDestination)
                    LabeledContent("Completed legs", value: simulation.completedLegs.formatted())
                } footer: {
                    if simulation.isClosedRoute {
                        Text("A closed loop continues in the same direction. A return trip retraces the path.")
                    } else {
                        Text("A round trip stops at the original start. For a circuit, close the route in the custom editor.")
                    }
                    if simulation.locksDestination && simulation.repeatsRoute {
                        Button("Stop at next endpoint") { simulation.playback = .once }
                    }
                }
                Section {
                    Button("Export GPX", systemImage: "square.and.arrow.up", action: export)
                    if let failure { Text(failure).foregroundStyle(.red) }
                } footer: {
                    Text("Exports the full route in the current direction using WGS 84 coordinates.")
                }
            }
            .navigationTitle("Route options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .fileExporter(isPresented: $exporting, document: document,
                          contentType: GPXDocument.type, defaultFilename: "WrapPin.gpx") { result in
                if case .failure(let error) = result { failure = error.localizedDescription }
                document = nil
            }
        }
    }

    private func export() {
        failure = nil
        do {
            let points = WalkingRoutePlanner.downsampleIfNeeded(
                simulation.routeCoordinates, limit: GPXRouteParser.maximumPointCount)
            let converted = points.map { coordinate in
                FixedCoordinateTransform.coordinates(for: LocationTarget(name: "", subtitle: "",
                    latitude: coordinate.latitude, longitude: coordinate.longitude), mode: simulation.coordinateMode)
            }
            document = GPXDocument(data: try GPXRouteWriter.track(converted))
            exporting = true
        } catch { failure = error.localizedDescription }
    }
}
