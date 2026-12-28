import SwiftUI

struct SessionMonitor: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let simulation: WalkingSimulationController

    func body(content: Content) -> some View {
        content
            .onAppear { model.routeController = simulation }
            .onChange(of: simulation.phase) {
                model.liveStatus.refresh(model)
#if os(iOS) && !targetEnvironment(simulator)
                if simulation.phase == .paused { model.deviceSession.accessorySession?.haltMovement() }
#endif
            }
            .onChange(of: model.deviceSession.isReconnecting) { model.liveStatus.refresh(model) }
            .onChange(of: scenePhase) { model.liveStatus.refresh(model) }
            .task(id: model.connectionState == .active) {
                while model.connectionState == .active && !Task.isCancelled {
                    model.liveStatus.refresh(model)
                    try? await Task.sleep(for: .seconds(30))
                }
            }
    }
}
