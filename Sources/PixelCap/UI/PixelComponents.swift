import SwiftUI

/// A hard-edged box: solid border, a light top-left and dark bottom-right bevel.
struct PixelBorder: ViewModifier {
    var fill: Color
    var border = Theme.ink
    var light = Theme.tileHighlight
    var dark = Theme.ink
    var width: CGFloat = 2

    func body(content: Content) -> some View {
        content
            .background {
                ZStack(alignment: .topLeading) {
                    fill
                    VStack(spacing: 0) { light.frame(height: 2); Spacer(minLength: 0); dark.frame(height: 2) }
                    HStack(spacing: 0) { light.frame(width: 2); Spacer(minLength: 0); dark.frame(width: 2) }
                }
            }
            .padding(width)
            .background(border)
    }
}

struct PixelButton: View {
    enum Look { case normal, gold }

    var title: String
    var look = Look.normal
    var label: String?
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(12, bold: true))
                .lineLimit(1)
                .foregroundStyle(!isEnabled ? Theme.tileHighlight : look == .gold ? Theme.ink : Theme.text)
                .frame(maxWidth: .infinity, minHeight: 28)
                .modifier(PixelBorder(
                    fill: look == .gold ? Theme.gold : Theme.tile,
                    light: look == .gold ? Theme.text : Theme.tileHighlight,
                    dark: look == .gold ? Theme.goldDark : Theme.ink))
        }
        .buttonStyle(PressDown())
        .accessibilityLabel(label ?? title)
    }
}

private struct PressDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .offset(y: configuration.isPressed ? 2 : 0)
    }
}

struct PixelToggle: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(Theme.font(10)).foregroundStyle(Theme.textMuted)
                Spacer()
                Text(isOn ? "ON" : "OFF").font(Theme.font(10, bold: true)).foregroundStyle(isOn ? Theme.green : Theme.textMuted)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Theme.empty
                    (isOn ? Theme.green : Theme.tileHighlight).frame(width: 14)
                }
                .frame(width: 32, height: 14)
                .padding(2)
                .background(Theme.ink)
            }
            .frame(minHeight: 28)
        }
        .buttonStyle(PressDown())
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }
}

struct PixelBatteryBar: View {
    var percent: Int
    var limit: Int?
    var color: Color

    private let cell: CGFloat = 24
    private let gap: CGFloat = 2

    var body: some View {
        let filled = Int((Double(percent) / 10).rounded())
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                HStack(spacing: gap) {
                    ForEach(0..<10, id: \.self) { index in
                        ZStack(alignment: .top) {
                            index < filled ? color : Theme.empty
                            if index < filled { Theme.greenLight.opacity(color == Theme.green ? 1 : 0).frame(height: 4) }
                        }
                        .frame(width: cell, height: 36)
                    }
                }
                .padding(4)
                .background(Theme.ink)
                .padding(4)
                .background(Theme.text)
                Theme.text.frame(width: 6, height: 20)
            }
            // The gold tick sits under the edge of the last cell allowed.
            ZStack(alignment: .leading) {
                Color.clear.frame(height: 8)
                if let limit, limit < 100 {
                    Theme.gold.frame(width: 6, height: 8)
                        .offset(x: 8 + CGFloat(limit) / 10 * (cell + gap) - gap / 2 - 3)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Battery \(percent)%")
    }
}

struct StatTile: View {
    var icon: PixelIcon.Art
    var title: String
    var value: String

    var body: some View {
        VStack(spacing: 6) {
            PixelIcon(art: icon)
            Text(title).font(Theme.font(10)).foregroundStyle(Theme.textMuted)
            Text(value).font(Theme.font(16, bold: true)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 82)
        .modifier(PixelBorder(fill: Theme.tile))
        .accessibilityElement(children: .combine)
    }
}
