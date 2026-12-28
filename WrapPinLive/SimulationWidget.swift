import ActivityKit
import WidgetKit
import SwiftUI

@main
struct SimulationWidget: Widget {
    private typealias Context = ActivityViewContext<SimulationAttributes>
    private var chinese: Bool { Locale.current.language.languageCode?.identifier == "zh" }

    private func label(_ context: Context) -> String {
        if context.isStale { return chinese ? "等待更新" : "Awaiting update" }
        if context.state.reconnecting { return chinese ? "正在重连" : "Reconnecting" }
        if context.state.paused { return chinese ? "路线已暂停" : "Paused" }
        if context.state.accessory { return chinese ? "外设定位" : "Accessory GPS" }
        return chinese ? "开发者定位" : "Developer Location"
    }

    private func stop(_ context: Context) -> some View {
        Button(intent: EndSimulationIntent(token: context.attributes.token)) {
            Label(chinese ? "停止并恢复" : "Stop & Restore", systemImage: "stop.fill")
                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8)
        }.buttonStyle(.bordered).tint(.red)
    }

    private func symbol(_ context: Context) -> some View {
        Image(systemName: context.isStale ? "clock" : context.state.paused ? "pause.fill" : "location.fill")
            .foregroundStyle(.cyan)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SimulationAttributes.self) { context in
            VStack(spacing: 10) {
                HStack {
                    symbol(context)
                    VStack(alignment: .leading) {
                        Text("WrapPin").font(.headline)
                        Text(label(context)).font(.caption)
                    }
                    Spacer()
                    stop(context)
                }
                if let value = context.state.percent {
                    HStack {
                        ProgressView(value: Double(value), total: 100).tint(.cyan)
                        Text("\(value)%").font(.caption.monospacedDigit())
                    }
                }
            }.padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label("WrapPin", systemImage: "location.fill") }
                DynamicIslandExpandedRegion(.trailing) { Text(label(context)).font(.caption) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        if let value = context.state.percent {
                            ProgressView(value: Double(value), total: 100).tint(.cyan)
                            Text("\(value)%").font(.caption.monospacedDigit())
                        }
                        stop(context)
                    }
                }
            } compactLeading: { symbol(context) }
              compactTrailing: {
                if context.isStale { Image(systemName: "clock") }
                else if let value = context.state.percent { Text("\(value)%").font(.caption2.monospacedDigit()) }
                else { Text("WP").font(.caption2.bold()) }
            } minimal: { symbol(context) }
        }
    }
}
