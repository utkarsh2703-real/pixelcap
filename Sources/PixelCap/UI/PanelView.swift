import PixelCapCore
import SwiftUI

/// Everything the panel shows, so it can be drawn without a live app.
struct PanelState {
    enum Problem: String {
        case unsupported = "UNSUPPORTED MACOS VERSION"
        case limitNotSet = "COULDN'T SET LIMIT"
        case loginItem = "COULDN'T CHANGE LOGIN"
        case storage = "COULDN'T SAVE SETTINGS"
    }

    var battery: BatteryInfo?
    var status: StatusLabel?
    var health: Int?
    var cycles: Int?
    var temperature: Double?
    var mode: Mode
    var limit: Int?
    var reason: String
    var toppingUp: Bool
    var launchAtLogin: Bool
    var problem: Problem?
}

struct PanelActions {
    var select: (Mode) -> Void = { _ in }
    var step: (Int) -> Void = { _ in }
    var topUp: () -> Void = {}
    var login: () -> Void = {}
    var retry: () -> Void = {}
    var quit: () -> Void = {}
}

struct LivePanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PanelView(state: model.panel, actions: PanelActions(
            select: model.select,
            step: model.stepManualLimit,
            topUp: model.toggleTopUp,
            login: model.toggleLaunchAtLogin,
            retry: model.retry,
            quit: { NSApp.terminate(nil) }))
    }
}

struct PanelView: View {
    var state: PanelState
    var actions = PanelActions()

    var body: some View {
        VStack(spacing: 10) {
            header
            battery
            HStack(spacing: 8) {
                StatTile(icon: .heart, title: "HEALTH", value: state.health.map { "\($0)%" } ?? "--")
                StatTile(icon: .cycle, title: "CYCLES", value: state.cycles.map(String.init) ?? "--")
                StatTile(icon: .thermometer, title: "TEMP", value: state.temperature.map { String(format: "%.1f°C", $0) } ?? "--")
            }
            HStack(spacing: 8) {
                ForEach(Mode.allCases, id: \.self) { mode in
                    PixelButton(title: mode.rawValue.uppercased(), look: state.mode == mode ? .gold : .normal) { actions.select(mode) }
                        .accessibilityAddTraits(state.mode == mode ? .isSelected : [])
                }
            }
            limitRow
            // Always takes a line, so the panel keeps its size between modes.
            problemOrReason
            PixelButton(title: state.toppingUp ? "CANCEL TOP UP" : "TOP UP TO 100%", look: state.toppingUp ? .gold : .normal, action: actions.topUp)
                .disabled(state.mode == .off)
            PixelToggle(title: "LAUNCH AT LOGIN", isOn: state.launchAtLogin, action: actions.login)
            PixelButton(title: "QUIT", action: actions.quit)
        }
        .padding(16)
        .frame(width: 312)
        .background(Theme.bg)
        .padding(4)
        .background(Theme.text)
        .background(Theme.shadow.offset(x: 8, y: 8))
        .padding([.trailing, .bottom], 8)
        .fixedSize()
    }

    private var header: some View {
        HStack {
            Text("PIXELCAP").font(Theme.font(16, bold: true)).foregroundStyle(Theme.text)
            Spacer()
            if let status = state.status {
                Text(status.rawValue)
                    .font(Theme.font(10, bold: true))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(status == .holding ? Theme.gold : status == .onBattery || status == .pluggedIn ? Theme.textMuted : Theme.green)
            }
        }
    }

    private var battery: some View {
        VStack(spacing: 0) {
            PixelBatteryBar(percent: state.battery?.percent ?? 0, limit: state.limit,
                            color: (state.battery?.percent ?? 0) <= 20 ? Theme.red : Theme.green)
            Text(state.battery.map { "\($0.percent)%" } ?? "--")
                .font(Theme.font(48, bold: true))
                .foregroundStyle(Theme.text)
                .background(Text(state.battery.map { "\($0.percent)%" } ?? "--").font(Theme.font(48, bold: true)).foregroundStyle(Theme.shadow).offset(x: 4, y: 4))
        }
    }

    private var limitRow: some View {
        HStack(spacing: 8) {
            Text("LIMIT").font(Theme.font(10)).foregroundStyle(Theme.textMuted)
            Spacer()
            if state.mode == .manual && !state.toppingUp {
                PixelButton(title: "<", label: "Lower limit") { actions.step(-1) }
                    .frame(width: 32)
                    .disabled(state.limit == Settings.validLimits.first)
            }
            Text(state.limit.map { "\($0)%" } ?? "NONE")
                .font(Theme.font(18, bold: true))
                .foregroundStyle(state.limit == nil ? Theme.textMuted : Theme.gold)
                .frame(minWidth: 64, alignment: state.mode == .manual && !state.toppingUp ? .center : .trailing)
            if state.mode == .manual && !state.toppingUp {
                PixelButton(title: ">", label: "Raise limit") { actions.step(1) }
                    .frame(width: 32)
                    .disabled(state.limit == Settings.validLimits.last)
            }
        }
        .frame(height: 32)
    }

    private var problemOrReason: some View {
        HStack {
            if let problem = state.problem {
                Text(problem.rawValue).foregroundStyle(Theme.red)
                Spacer()
                if problem != .unsupported {
                    PixelButton(title: "RETRY", action: actions.retry).frame(width: 72)
                }
            } else {
                Text(message).foregroundStyle(Theme.textMuted)
                Spacer()
            }
        }
        .font(Theme.font(10))
        .lineLimit(1)
        .frame(height: 32)
    }

    private var message: String {
        if state.toppingUp { return "CHARGING TO 100% ONCE" }
        switch state.mode {
        case .auto: return state.reason
        case .manual: return "YOU SET THIS LIMIT"
        case .off: return "MACOS IS IN CHARGE"
        }
    }
}
