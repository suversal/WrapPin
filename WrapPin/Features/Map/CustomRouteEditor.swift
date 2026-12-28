import MapKit
import SwiftUI
import UniformTypeIdentifiers

struct CustomRouteDraft: Identifiable {
    let id = UUID()
    let start: LocationTarget?
    let camera: MapCameraPosition
    var coordinates: [CLLocationCoordinate2D]? = nil
    var coordinateMode: FixedCoordinateMode = .wgs84
    var waypoints: [RouteWaypoint]? = nil
    var speed: Double = 5
    var routingStyle: CustomRouteRoutingStyle = .straightLine
}

struct CustomRouteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var points: [RouteWaypoint]
    @State private var coordinateMode: FixedCoordinateMode
    @State private var routingStyle: CustomRouteRoutingStyle
    @State private var camera: MapCameraPosition
    @State private var isDrawing = false
    @State private var isImporting = false
    @State private var importTask: Task<Void, Never>?
    @State private var isReadingFile = false
    @State private var segments: [GPXRouteSegment] = []
    @State private var isChoosingSegment = false
    @State private var placePicker: RoutePlacePickerRequest?
    @State private var visibleRegion: MKCoordinateRegion?
    private enum Confirmation: Equatable { case discardChanges, clearRoute, failure(String) }
    @State private var confirmation: Confirmation?
    @State private var undoStates: [RouteEditSnapshot] = []
    @State private var previewRoute: SimulationRoute?
    @State private var previewRoutes: [SimulationRoute] = []
    @State private var isCalculatingRoadRoute = false
    @State private var roadRoutingError: String?
    @State private var roadRoutingTask: Task<Void, Never>?
    private enum PanelStop: Int { case collapsed, medium, expanded }
    @State private var panelStop: PanelStop = .medium
    @State private var panelDrag: CGFloat = 0
    @GestureState private var isPanelDragging = false
    @State private var locationModel: MapViewModel
    @State private var isWaitingForCurrentLocation = false
    @State private var reportsLocationErrors = false
    @State private var isPickingOnMap = false
    @State private var mapCandidate: CLLocationCoordinate2D?
    @State private var mapSelectionReturnStop: PanelStop = .medium
    @State private var speed: Double
    @State private var isShowingOptions = false
    @State private var mapSize: CGSize = .zero
    private let initialPoints: [RouteWaypoint]
    private let initialSpeed: Double
    private let initialCoordinateMode: FixedCoordinateMode
    private let initialRoutingStyle: CustomRouteRoutingStyle
    let onPreview: ([RouteWaypoint], FixedCoordinateMode, Double, CustomRouteRoutingStyle, [SimulationRoute]?) throws -> Void

    init(
        draft: CustomRouteDraft,
        locationModel: MapViewModel? = nil,
        onPreview: @escaping ([RouteWaypoint], FixedCoordinateMode, Double, CustomRouteRoutingStyle, [SimulationRoute]?) throws -> Void
    ) {
        let initialPoints = draft.waypoints ?? draft.coordinates.map { coordinates in
            coordinates.map { RouteWaypoint(coordinate: $0) }
        } ?? draft.start.map { [RouteWaypoint(target: $0)] } ?? []
        self.initialPoints = initialPoints
        initialSpeed = draft.speed
        initialCoordinateMode = draft.coordinateMode
        initialRoutingStyle = draft.routingStyle
        _points = State(initialValue: initialPoints)
        let straightRoute = draft.routingStyle == .straightLine
            ? (try? SimulationRoute(coordinates: initialPoints.map(\.coordinate), name: ""))
            : nil
        _previewRoute = State(initialValue: straightRoute)
        _previewRoutes = State(initialValue: straightRoute.map { [$0] } ?? [])
        _coordinateMode = State(initialValue: draft.coordinateMode)
        _routingStyle = State(initialValue: draft.routingStyle)
        let model = locationModel ?? MapViewModel(selectsFirstSearchResult: false, enablesSearchSuggestions: false)
        _locationModel = State(initialValue: model)
        if initialPoints.isEmpty, let coordinate = model.currentRealCoordinate {
            _camera = State(initialValue: .region(MKCoordinateRegion(center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025))))
        } else {
            _camera = State(initialValue: draft.camera)
        }
        _speed = State(initialValue: draft.speed)
        self.onPreview = onPreview
    }

    private var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }
    private var route: SimulationRoute? { previewRoute }
    private var hasChanges: Bool {
        points != initialPoints
            || coordinateMode != initialCoordinateMode
            || speed != initialSpeed
            || routingStyle != initialRoutingStyle
    }

    var body: some View {
        GeometryReader { geometry in
            let division = MapLayoutMetrics.DivisionGuide.from(geometry)
            let isWide = MapLayoutMetrics.usesSidebar(for: geometry.size, division: division)
            let sidebarWidth = MapLayoutMetrics.sidebarWidth(for: geometry.size, division: division)
            let hingeGap = MapLayoutMetrics.sidebarHingeGap(
                for: geometry.size,
                sidebarWidth: sidebarWidth,
                division: division
            )
            let heights = panelHeights(for: geometry, division: division)
            let height = DockDetentPhysics.rubberBandedHeight(
                raw: heights[panelStop.rawValue] - panelDrag,
                minimum: heights[0],
                maximum: heights[2]
            )
            Group {
                if isWide {
                    HStack(spacing: 0) {
                        if !isPickingOnMap {
                            sidebarEditor
                                .frame(width: sidebarWidth)
                                .transition(
                                    reduceMotion
                                        ? .opacity : .move(edge: .leading).combined(with: .opacity))
                            Divider()
                                .ignoresSafeArea(edges: [.top, .bottom])
                            if hingeGap > 0 {
                                Color.clear
                                    .frame(width: hingeGap)
                                    .allowsHitTesting(false)
                            }
                        }
                        ZStack(alignment: .bottom) {
                            routeMap.ignoresSafeArea()
                            if isPickingOnMap {
                                VStack {
                                    headerBar
                                    Spacer()
                                }
                                VStack(alignment: .trailing, spacing: 10) {
                                    routeMapControls
                                        .padding(.trailing, 4)
                                    VStack(spacing: 0) {
                                        mapSelectionContent
                                            .padding(.top, 14)
                                            .padding(.bottom, 12)
                                    }
                                    .frame(maxWidth: 480)
                                    .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                                    .background { MapFloatingPanelBackground(isExpanded: false) }
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, 8)
                            } else {
                                VStack {
                                    Spacer()
                                    HStack {
                                        Spacer()
                                        routeMapControls
                                    }
                                    .padding(16)
                                }
                            }
                        }
                    }
                } else {
                    ZStack(alignment: .bottom) {
                        routeMap.ignoresSafeArea()
                        VStack {
                            headerBar
                            Spacer()
                        }
                        VStack(alignment: .trailing, spacing: 10) {
                            if panelStop != .expanded {
                                routeMapControls
                                    .padding(.trailing, 4)
                            }
                            VStack(spacing: 0) {
                                panelHandle(heights: heights)
                                if isPickingOnMap { mapSelectionContent }
                                else if panelStop == .collapsed {
                                    HStack {
                                        Text("Route points").font(.headline)
                                        Spacer()
                                        Text("\(points.count)").foregroundStyle(.secondary)
                                        Button("Edit route") { setPanel(.medium) }
                                    }.padding(.horizontal, 20)
                                    Spacer(minLength: 0)
                                } else {
                                    HStack {
                                        Text(panelStop == .expanded ? "Edit route" : "Route points").font(.headline)
                                        Text("\(points.count)").font(.subheadline).foregroundStyle(.secondary)
                                        Spacer()
                                        if panelStop == .expanded {
                                            Button("Clear all route points", role: .destructive) { confirmation = .clearRoute }
                                                .font(.subheadline).frame(minHeight: 44)
                                                .disabled(points.isEmpty || isReadingFile)
                                                .accessibilityIdentifier("customRoute.clearAll")
                                        } else if isCalculatingRoadRoute {
                                            ProgressView().controlSize(.small)
                                        } else if let route {
                                            Text(route.distance.formatted(.number.precision(.fractionLength(1))) + " m")
                                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                        }
                                    }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                        .padding(.horizontal, 20).padding(.bottom, 2)
                                    routingStylePicker
                                        .padding(.horizontal, 20)
                                        .padding(.bottom, 4)
                                    waypointSectionList(showExpandedDetails: panelStop == .expanded)
                                    addAndPickRow
                                }
                                if !isPickingOnMap { previewAction }
                            }
                            .frame(height: height, alignment: .top)
                            .onChange(of: isPanelDragging) { _, dragging in
                                if !dragging && panelDrag != 0 {
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
                                        panelDrag = 0
                                    }
                                }
                            }
                            .sensoryFeedback(.impact(weight: .light), trigger: panelStop)
                            .frame(maxWidth: 600)
                            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                            .background { MapFloatingPanelBackground(isExpanded: panelStop == .expanded) }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                mapSize = geometry.size
                if routingStyle.isRoadRouted && points.count >= 2 {
                    rebuildPreviewRoute()
                }
                if points.isEmpty { requestCurrentPosition(reportErrors: false) }
                else { fitRoute() }
            }
            .onChange(of: locationModel.realLocationRevision) { _, _ in
                if isWaitingForCurrentLocation { applyCurrentPositionIfAvailable() }
            }
            .onChange(of: locationModel.isFindingRealLocation) { _, finding in
                if !finding && isWaitingForCurrentLocation {
                    applyCurrentPositionIfAvailable()
                    isWaitingForCurrentLocation = false
                    if reportsLocationErrors, let message = locationModel.errorMessage { showError(message) }
                }
            }
            .onChange(of: geometry.size) { _, size in mapSize = size }
            .interactiveDismissDisabled(hasChanges || isReadingFile)
            .onChange(of: points) { _, _ in
                // Rebuild the polyline only when edits change points, never on map pans.
                rebuildPreviewRoute()
            }
            .onChange(of: routingStyle) { _, _ in
                rebuildPreviewRoute()
            }
            .fullScreenCover(isPresented: $isDrawing) {
                RouteDrawingView(camera: visibleRegion.map { .region($0) } ?? camera, seed: points) { result in
                    rememberEdit()
                    points = result
                    fitRoute()
                }
            }
            .fileImporter(isPresented: $isImporting,
                          allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml, .xml],
                          allowsMultipleSelection: false, onCompletion: importFile)
            .sheet(isPresented: $isChoosingSegment) {
                NavigationStack {
                    List(segments) { segment in
                        Button {
                            use(segment)
                            isChoosingSegment = false
                        } label: {
                            Text(String(format: NSLocalizedString("Segment %lld · %lld points", comment: ""), segment.id + 1, segment.coordinates.count))
                        }
                        .frame(minHeight: 44)
                    }
                    .navigationTitle("Choose GPX segment")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { isChoosingSegment = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $isShowingOptions) { routeOptions }
            .sheet(item: $placePicker) { request in
                RoutePlacePicker(request: request) { target in
                    var updated = points
                    if request.role.apply(target, to: &updated, limit: GPXRouteParser.maximumPointCount) {
                        rememberEdit()
                        points = updated
                        fitRoute()
                        confirmation = nil
                    } else {
                        showError(GPXRouteError.tooLarge.localizedDescription)
                    }
                }
            }
            .alert(
                confirmationTitle,
                isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } })
            ) {
                if confirmation == .discardChanges {
                    Button("Discard Changes", role: .destructive) { dismiss() }
                    Button("Keep Editing", role: .cancel) {}
                } else if confirmation == .clearRoute {
                    Button("Clear all route points", role: .destructive) { rememberEdit(); points = [] }
                    Button("Cancel", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: {
                if case .failure(let message) = confirmation { Text(message) }
                else if confirmation == .clearRoute {
                    Text("This removes every route point. Use Undo last change to restore them.")
                }
            }
            .onDisappear {
                importTask?.cancel()
                roadRoutingTask?.cancel()
            }
        }
    }

    private var confirmationTitle: String {
        switch confirmation {
        case .discardChanges: String(localized: "Discard route changes?")
        case .clearRoute: String(localized: "Clear all route points?")
        case .failure, .none: String(localized: "Route needs attention")
        }
    }

    private func showError(_ message: String) { confirmation = .failure(message) }

    private var mapWaypoints: [(offset: Int, element: RouteWaypoint)] {
        let indexed = Array(points.enumerated())
        return points.count <= 100 ? indexed : indexed.filter { $0.offset == 0 || $0.offset == points.count - 1 }
    }

    private var headerBar: some View {
        LiquidGlassContainer(spacing: 10) {
            HStack {
                Button {
                    if hasChanges { confirmation = .discardChanges }
                    else { dismiss() }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .liquidGlassControl(in: Circle())
                }
                .wrapPinGlassButtonStyle()
                .accessibilityLabel("Cancel")
                .accessibilityIdentifier("customRoute.cancel")
                Spacer()
                Text("Custom route").font(.headline)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .liquidGlassSurface(in: Capsule())
                Spacer()
                if !isPickingOnMap && routingStyle == .straightLine {
                    Button { isDrawing = true } label: {
                        Image(systemName: "pencil.tip").frame(width: 44, height: 44)
                            .liquidGlassControl(in: Circle())
                    }.accessibilityLabel("Draw route").disabled(isReadingFile)
                } else {
                    Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                }
            }
        }
        .font(.system(size: 17, weight: .semibold))
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private var routeMapControls: some View {
        VStack(spacing: 10) {
            Button(action: fitRoute) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
                .accessibilityLabel("Show whole route")
                .accessibilityIdentifier("customRoute.overview")
                .disabled(points.isEmpty)
            Button { requestCurrentPosition(reportErrors: true) } label: {
                Group {
                    if isWaitingForCurrentLocation { ProgressView().controlSize(.small) }
                    else { Image(systemName: "location.fill") }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .foregroundStyle(.blue)
            .disabled(isWaitingForCurrentLocation)
            .accessibilityLabel("Show my current location")
            .accessibilityIdentifier("customRoute.currentLocation")
        }
        .wrapPinGlassButtonStyle()
        .font(.system(size: 17, weight: .semibold))
        .liquidGlassSurface(
            in: RoundedRectangle(cornerRadius: 22, style: .continuous),
            interactive: true
        )
    }

    private var sidebarEditor: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    if hasChanges { confirmation = .discardChanges }
                    else { dismiss() }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
                .accessibilityIdentifier("customRoute.cancel")

                Text("Custom route")
                    .font(.headline)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Button("Clear all route points", role: .destructive) { confirmation = .clearRoute }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .disabled(points.isEmpty || isReadingFile)
                    .accessibilityIdentifier("customRoute.clearAll")
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)

            HStack {
                Text("Route points").font(.subheadline.weight(.semibold))
                Text("\(points.count)").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if isCalculatingRoadRoute {
                    ProgressView().controlSize(.small)
                } else if let route {
                    Text(route.distance.formatted(.number.precision(.fractionLength(1))) + " m")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)

            routingStylePicker
                .padding(.horizontal, 20)
                .padding(.bottom, 6)

            waypointSectionList(showExpandedDetails: true)
            addAndPickRow
            previewAction
        }
        .background(
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea(edges: [.leading, .top, .bottom])
        )
    }

    private func waypointSectionList(showExpandedDetails: Bool) -> some View {
        List {
            waypointList(showExpandedDetails: showExpandedDetails)
            if showExpandedDetails {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Label("Simulation speed", systemImage: "speedometer")
                            Spacer(minLength: 8)
                            Text("\(speed, specifier: "%.1f") km/h").monospacedDigit()
                        }.font(.subheadline)
                        HStack {
                            Button("Walking") { speed = 5 }
                            Button("Run") { speed = 10 }
                            Button("Cycling") { speed = 18 }
                            Button("Driving") { speed = 60 }
                        }.buttonStyle(.bordered).controlSize(.small)
                        Slider(value: $speed, in: 0.1...240, step: 0.1)
                            .accessibilityLabel("Simulation speed")
                            .accessibilityIdentifier("customRoute.speed")
                            .accessibilityValue(String(format: "%.1f", speed))
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)

                    editorControls
                        .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
                        .listRowBackground(Color.clear)

                    Text(
                        routingStyle.isRoadRouted
                            ? String(localized: "Routes follow roads through each point in order. Hold the right handle to reorder.")
                            : String(localized: "Points connect with straight lines in order. Hold the right handle to reorder.")
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 8, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.vertical, 0, for: .scrollContent)
        .listSectionSpacing(4)
        .environment(\.editMode, .constant(.active))
        .accessibilityIdentifier("customRoute.scroll")
    }

    private var addAndPickRow: some View {
        HStack(spacing: 12) {
            addButton.frame(maxWidth: .infinity)
            Button(action: beginMapSelection) {
                Label("Pick on map", systemImage: "mappin.and.ellipse")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .buttonStyle(.plain).foregroundStyle(.tint)
        .font(.subheadline.weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 20)
    }

    private func panelHeights(
        for geometry: GeometryProxy,
        division: MapLayoutMetrics.DivisionGuide
    ) -> [CGFloat] {
        MapLayoutMetrics.customRoutePanelHeights(
            availableHeight: geometry.size.height,
            isPickingOnMap: isPickingOnMap,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            division: division
        )
    }

    private func setPanel(_ stop: PanelStop, animated: Bool = true) {
        let update = {
            panelDrag = 0
            panelStop = stop
            if stop != .collapsed { isPickingOnMap = false; mapCandidate = nil }
        }
        if animated && !reduceMotion {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86), update)
        } else {
            update()
        }
    }

    private func panelHandle(heights: [CGFloat]) -> some View {
        Capsule().fill(.secondary.opacity(0.45)).frame(width: 38, height: 5)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture {
                let next: PanelStop = panelStop == .collapsed ? .medium : .collapsed
                setPanel(next)
            }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .updating($isPanelDragging) { _, state, _ in state = true }
                .onChanged { value in
                    if abs(value.translation.height) >= abs(value.translation.width) * 0.7 {
                        panelDrag = value.translation.height
                    }
                }
                .onEnded { value in
                    let nextIndex = DockDetentPhysics.targetDetentIndex(
                        currentIndex: panelStop.rawValue,
                        heights: heights,
                        translation: value.translation.height,
                        predictedTranslation: value.predictedEndTranslation.height
                    )
                    setPanel(PanelStop(rawValue: nextIndex) ?? .medium)
                })
            .accessibilityElement()
            .accessibilityLabel("Route panel handle")
            .accessibilityValue(panelStop == .expanded ? String(localized: "Full panel") : panelStop == .medium ? String(localized: "Half panel") : String(localized: "Compact panel"))
            .accessibilityIdentifier("customRoute.panelHandle")
            .accessibilityAction(named: Text("Expand route panel")) { setPanel(.expanded) }
            .accessibilityAction(named: Text("Collapse route panel")) { setPanel(.collapsed) }
    }

    private var nextPointTitle: LocalizedStringKey {
        points.isEmpty ? "First, choose the start" : points.count == 1 ? "Next, choose the destination" : "Add a waypoint before the destination"
    }

    private var nextPointAction: LocalizedStringKey {
        points.isEmpty ? "Set as start" : points.count == 1 ? "Set as destination" : "Add waypoint"
    }

    private func applyCurrentPositionIfAvailable() {
        guard let coordinate = locationModel.currentRealCoordinate else { return }
        camera = .region(MKCoordinateRegion(center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)))
        isWaitingForCurrentLocation = false
    }

    private func requestCurrentPosition(reportErrors: Bool) {
        reportsLocationErrors = reportErrors
        isWaitingForCurrentLocation = true
        applyCurrentPositionIfAvailable()
        if !isWaitingForCurrentLocation { return }
        if reportErrors { locationModel.showCurrentLocation() }
        else { locationModel.prepareCurrentLocation(recenter: true) }
        if !locationModel.isFindingRealLocation {
            isWaitingForCurrentLocation = false
            if reportErrors, let message = locationModel.errorMessage { showError(message) }
        }
    }

    private func beginMapSelection() {
        mapSelectionReturnStop = panelStop == .expanded ? .expanded : .medium
        mapCandidate = nil
        panelDrag = 0
        panelStop = .collapsed
        isPickingOnMap = true
    }

    private func finishMapSelection() {
        isPickingOnMap = false
        mapCandidate = nil
        setPanel(mapSelectionReturnStop)
    }

    private var mapSelectionContent: some View {
        VStack(spacing: 6) {
            Text(nextPointTitle).font(.subheadline.weight(.semibold))
            Text(mapCandidate == nil ? "Tap the map to select a point" : "Tap elsewhere to change the selected point")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
            HStack(spacing: 12) {
                Button(action: finishMapSelection) {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .wrapPinSecondaryButton()
                .accessibilityIdentifier("customRoute.cancelMapPoint")
                Button(action: confirmMapPoint) {
                    Text(nextPointAction).frame(maxWidth: .infinity)
                }
                .wrapPinPrimaryButton()
                .disabled(mapCandidate == nil || isReadingFile)
                .accessibilityIdentifier("customRoute.confirmMapPoint")
                .accessibilityValue(mapCandidate.map { String(format: "%.5f, %.5f", $0.latitude, $0.longitude) } ?? "")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 20).padding(.bottom, 12)
    }

    private func confirmMapPoint() {
        guard let coordinate = mapCandidate else { return }
        var updated = points
        let role: RoutePointRole = points.isEmpty ? .start : points.count == 1 ? .destination : .waypoint
        if role.apply(LocationTarget(name: String(localized: "Map point"), subtitle: "", latitude: coordinate.latitude, longitude: coordinate.longitude),
                      to: &updated, limit: GPXRouteParser.maximumPointCount) {
            rememberEdit()
            points = updated
            finishMapSelection()
        } else { showError(GPXRouteError.tooLarge.localizedDescription) }
    }

    private var routeMap: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if let route { MapPolyline(route.polyline).stroke(.blue, lineWidth: 5) }
                ForEach(mapWaypoints, id: \.element.id) { index, point in
                    Annotation(label(for: index), coordinate: point.coordinate) {
                        Text("\(index + 1)").font(.caption.bold()).padding(8)
                            .foregroundStyle(.white)
                            .background(index == 0 ? .green : index == points.count - 1 ? .orange : .blue, in: Circle())
                    }
                }
                if isPickingOnMap, let mapCandidate {
                    Annotation("Selected point", coordinate: mapCandidate, anchor: .center) {
                        ZStack {
                            Image(systemName: "scope")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 36, height: 36)
                                .liquidGlassSurface(in: Circle())
                            Circle()
                                .fill(.blue)
                                .frame(width: 4.5, height: 4.5)
                        }
                        .allowsHitTesting(false)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .onMapCameraChange { context in visibleRegion = context.region }
            .simultaneousGesture(SpatialTapGesture().onEnded { event in
                guard isPickingOnMap, !isReadingFile,
                      let coordinate = proxy.convert(event.location, from: .local),
                      CLLocationCoordinate2DIsValid(coordinate) else { return }
                mapCandidate = coordinate
            })
            .accessibilityIdentifier("customRoute.map")
        }
    }

    private var previewAction: some View {
        Button {
            do {
                let precalculated = routingStyle.isRoadRouted ? previewRoutes : nil
                try onPreview(points, coordinateMode, speed, routingStyle, precalculated)
                dismiss()
            } catch {
                showError(error.localizedDescription)
            }
        } label: {
            HStack(spacing: 8) {
                if isReadingFile {
                    ProgressView()
                    Text("Importing GPX…")
                } else if isCalculatingRoadRoute {
                    ProgressView()
                    Text("Planning road route…")
                } else {
                    Label(
                        "Preview Route",
                        systemImage: routingStyle == .drivingRoads ? "car.fill" : "figure.walk"
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
        .wrapPinPrimaryButton()
        .disabled(route == nil || isReadingFile || isCalculatingRoadRoute)
        .accessibilityIdentifier("customRoute.preview")
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var routingStylePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Route style", selection: $routingStyle) {
                ForEach(CustomRouteRoutingStyle.allCases) { style in
                    Text(style.shortTitle).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .disabled(isReadingFile)
            .accessibilityIdentifier("customRoute.routingStyle")

            if let roadRoutingError {
                Text(roadRoutingError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func rebuildPreviewRoute() {
        roadRoutingTask?.cancel()
        roadRoutingTask = nil
        roadRoutingError = nil

        guard let mode = routingStyle.roadMode else {
            isCalculatingRoadRoute = false
            let straight = try? SimulationRoute(coordinates: coordinates, name: "")
            previewRoute = straight
            previewRoutes = straight.map { [$0] } ?? []
            return
        }

        let currentCoordinates = coordinates
        guard currentCoordinates.count >= 2 else {
            isCalculatingRoadRoute = false
            previewRoute = nil
            previewRoutes = []
            return
        }

        if currentCoordinates.count > CustomRouteRoutingStyle.maximumRoadWaypointCount {
            isCalculatingRoadRoute = false
            previewRoute = nil
            previewRoutes = []
            roadRoutingError = CustomRoadRoutingError.tooManyWaypoints(
                CustomRouteRoutingStyle.maximumRoadWaypointCount
            ).localizedDescription
            return
        }

        isCalculatingRoadRoute = true
        roadRoutingTask = Task { @MainActor in
            do {
                let calculated = try await WalkingRoutePlanner.calculateCustomRoadRoutes(
                    through: currentCoordinates,
                    mode: mode,
                    name: ""
                )
                guard !Task.isCancelled else { return }
                previewRoutes = calculated
                previewRoute = calculated.first
                isCalculatingRoadRoute = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                previewRoutes = []
                previewRoute = nil
                isCalculatingRoadRoute = false
                roadRoutingError = (error as? LocalizedError)?.errorDescription ?? (
                    mode == .walking
                        ? String(localized: "Walking directions are unavailable. Check Location access and your internet connection, then try again.")
                        : String(localized: "Driving directions are unavailable. Check Location access and your internet connection, then try again.")
                )
            }
        }
    }

    private var canCloseRoute: Bool {
        let limit = routingStyle == .straightLine ? GPXRouteParser.maximumPointCount : CustomRouteRoutingStyle.maximumRoadWaypointCount
        guard points.count >= 2, points.count < limit, let first = points.first, let last = points.last else { return false }
        return MKMapPoint(first.coordinate).distance(to: MKMapPoint(last.coordinate)) > 0.01
    }

    private var editorControls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                importButton.frame(maxWidth: .infinity, alignment: .leading)
                Button("Draw route", systemImage: "pencil.tip") { isDrawing = true }
                    .foregroundStyle(.tint).frame(minHeight: 44)
                    .disabled(routingStyle != .straightLine)
                    .accessibilityIdentifier("customRoute.draw")
                undoButton.frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack {
                Button("Reverse route", systemImage: "arrow.left.arrow.right") {
                    rememberEdit()
                    points.reverse()
                }.disabled(points.count < 2)
                Spacer()
                Button("Close route", systemImage: "arrow.trianglehead.clockwise") {
                    guard let first = points.first else { return }
                    rememberEdit()
                    points.append(RouteWaypoint(coordinate: first.coordinate, name: first.name, address: first.address))
                }.disabled(!canCloseRoute)
            }.frame(minHeight: 44).foregroundStyle(.tint)
            if routingStyle != .straightLine {
                Text("Choose straight lines to draw freely.").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button { isShowingOptions = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "slider.horizontal.3").frame(width: 24)
                        Text("Route options")
                        Spacer(minLength: 8)
                        Text(coordinateMode == .wgs84 ? "WGS84" : "GCJ-02").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("customRoute.options")

            }
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .disabled(isReadingFile)
    }

    private var routeOptions: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Coordinate mode", selection: $coordinateMode) {
                        Text("WGS84 unchanged").tag(FixedCoordinateMode.wgs84)
                        Text("GCJ-02 correction").tag(FixedCoordinateMode.gcj02)
                    }
                    .pickerStyle(.inline)
                } footer: {
                    Text("GPX coordinates use WGS84 by default.")
                }
                Section {
                    Text("Route calculation and GPX processing stay on this device. Map tiles may still need an internet connection.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Route options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isShowingOptions = false } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func fitRoute() {
        guard let first = points.first else { return }
        if let geometry = try? SimulationRoute(coordinates: coordinates, name: "") {
            let rect = geometry.polyline.boundingMapRect
            var visible = rect.insetBy(dx: -max(rect.width * 0.2, 300), dy: -max(rect.height * 0.2, 300))
            // Reserve the lower map area covered by the compact bottom route panel.
            let coveredFraction = MapLayoutMetrics.usesSidebar(for: mapSize)
                ? 0
                : min(0.55, 320 / max(mapSize.height, 640))
            if coveredFraction > 0 {
                visible.size.height /= 1 - coveredFraction
            }
            camera = .rect(visible)
        } else {
            camera = .region(MKCoordinateRegion(center: first.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
        }
    }

    private var importButton: some View {
        Button { isImporting = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down").frame(width: 24)
                Text("Import GPX")
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.tint)
        .accessibilityIdentifier("customRoute.import")
    }

    private var addButton: some View {
        Button(points.isEmpty ? "Choose route start" : points.count == 1 ? "Choose destination" : "Add waypoint", systemImage: "plus") {
            showPlacePicker(points.isEmpty ? .start : points.count == 1 ? .destination : .waypoint)
        }
        .frame(minHeight: 44)
        .buttonStyle(.plain)
        .controlSize(.small)
        .disabled(isReadingFile || points.count >= GPXRouteParser.maximumPointCount)
        .accessibilityIdentifier("customRoute.addWaypoint")
    }

    private func showPlacePicker(_ role: RoutePointRole) {
        let region = visibleRegion ?? points.last.map {
            MKCoordinateRegion(center: $0.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
        }
        placePicker = RoutePlacePickerRequest(role: role, region: region)
    }

    private var undoButton: some View {
        Button {
            guard let previous = undoStates.popLast() else { return }
            points = previous.points
            coordinateMode = previous.coordinateMode
            confirmation = nil
            fitRoute()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.uturn.backward").frame(width: 24)
                Text("Undo route edit")
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.tint)
        .disabled(undoStates.isEmpty)
    }

    @ViewBuilder
    private func waypointList(showExpandedDetails: Bool) -> some View {
        if route == nil && showExpandedDetails {
            Text("Choose at least two different route points to preview.")
                .font(.caption).foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
        }
        if points.isEmpty {
            routePlaceholder("Choose route start", role: .start)
                .listRowBackground(Color.clear)
        }
        ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
            HStack(spacing: 0) {
                Button { showPlacePicker(.replace(point.id)) } label: {
                    HStack(spacing: 12) {
                        Circle().fill(index == 0 ? .green : index == points.count - 1 ? .orange : .blue)
                            .frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(for: index)).font(.caption).foregroundStyle(.secondary)
                            Text(point.name ?? String(localized: "Map point"))
                                .font(.body.weight(.medium)).foregroundStyle(.primary)
                                .lineLimit(showExpandedDetails ? nil : 1)
                            if showExpandedDetails {
                                Text(point.address.flatMap { $0.isEmpty ? nil : $0 } ?? String(format: "%.5f, %.5f", point.coordinate.latitude, point.coordinate.longitude))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: showExpandedDetails ? 56 : 44, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Searches for a replacement route point")
                .accessibilityIdentifier("customRoute.point.\(point.id.uuidString)")
                Button { removePoint(point.id) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete route point")
                .accessibilityValue(point.name ?? label(for: index))
                .accessibilityHint("Removes only this point")
                .accessibilityIdentifier("customRoute.delete.\(point.id.uuidString)")
            }
            .disabled(isReadingFile)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 16))
            .contextMenu {
                Button("Show route point", systemImage: "mappin") {
                    camera = .region(MKCoordinateRegion(center: point.coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
                }
                Button("Delete route point", systemImage: "trash", role: .destructive) {
                    removePoint(point.id)
                }
            }
        }
        .onMove { source, destination in
            rememberEdit()
            points.move(fromOffsets: source, toOffset: destination)
        }
        .moveDisabled(isReadingFile)
        if points.count < 2 {
            routePlaceholder("Choose destination", role: .destination)
                .disabled(points.isEmpty).listRowBackground(Color.clear)
        }
    }

    private func removePoint(_ id: UUID) {
        guard points.contains(where: { $0.id == id }) else { return }
        rememberEdit()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
            points.removeAll { $0.id == id }
        }
    }

    private func routePlaceholder(_ title: LocalizedStringKey, role: RoutePointRole) -> some View {
        Button { showPlacePicker(role) } label: {
            Label(title, systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    private func label(for index: Int) -> String {
        if index == 0 { return String(localized: "Route Start") }
        if index == points.count - 1 { return String(localized: "Destination") }
        return String(format: NSLocalizedString("Waypoint %lld", comment: ""), index)
    }

    private struct RouteEditSnapshot {
        let points: [RouteWaypoint]
        let coordinateMode: FixedCoordinateMode
    }

    private func rememberEdit() {
        undoStates.append(RouteEditSnapshot(points: points, coordinateMode: coordinateMode))
        if undoStates.count > 20 { undoStates.removeFirst() }
    }

    private func importFile(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let failure):
            if (failure as NSError).code != NSUserCancelledError { showError(failure.localizedDescription) }
        case .success(let urls):
            guard let url = urls.first else { return }
            isReadingFile = true
            confirmation = nil
            importTask = Task { @MainActor in
                defer { isReadingFile = false }
                do {
                    let imported = try await Task.detached(priority: .userInitiated) {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        // Bound the read itself, including providers without a known file size.
                        let handle = try FileHandle(forReadingFrom: url)
                        defer { try? handle.close() }
                        let data = try handle.read(upToCount: GPXRouteParser.maximumFileSize + 1) ?? Data()
                        return try GPXRouteParser.parse(data)
                    }.value
                    guard !Task.isCancelled else { return }
                    if imported.count == 1 { use(imported[0]) }
                    else { segments = imported; isChoosingSegment = true }
                } catch {
                    guard !Task.isCancelled else { return }
                    showError(error.localizedDescription)
                }
            }
        }
    }

    private func use(_ segment: GPXRouteSegment) {
        guard let route = try? SimulationRoute(coordinates: segment.coordinates, name: "") else {
            showError(GPXRouteError.invalidPoints.localizedDescription); return
        }
        rememberEdit()
        coordinateMode = .wgs84
        routingStyle = .straightLine
        points = segment.coordinates.map { RouteWaypoint(coordinate: $0) }
        let rect = route.polyline.boundingMapRect
        camera = .rect(rect.insetBy(dx: -max(rect.width * 0.2, 300), dy: -max(rect.height * 0.2, 300)))
        confirmation = nil
    }
}
