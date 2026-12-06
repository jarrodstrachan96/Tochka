import AppKit
import SwiftUI

/// Tochka's brand, from the icon set in Design/Icon.
enum Brand {
    /// Accent blue, #3D6BFF.
    static let accent = Color(red: 0x3D / 255, green: 0x6B / 255, blue: 0xFF / 255)
    static let accentDeep = Color(red: 0x2A / 255, green: 0x4F / 255, blue: 0xD6 / 255)
    static let gradient = LinearGradient(colors: [accent, accentDeep], startPoint: .top, endPoint: .bottom)

    /// Pass as an IconTile `symbol` to draw the Tochka mark instead of an SF Symbol.
    static let symbol = "tochka.mark"

    /// The Tochka mark (a T and a point inside a ring) as a template image: the menu bar icon.
    @MainActor static let markImage: NSImage? = {
        let image = Bundle.main.image(forResource: "MenuBarIcon")
        image?.isTemplate = true
        return image
    }()

    /// The mark as a SwiftUI image, falling back to a similar SF Symbol outside the app bundle.
    @MainActor static func mark(size: CGFloat) -> some View {
        Group {
            if let markImage {
                Image(nsImage: markImage)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "smallcircle.filled.circle")
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: size, height: size)
    }
}

/// An SF Symbol, or the Tochka mark when `name` is `Brand.symbol`.
struct SymbolImage: View {
    let name: String
    let size: CGFloat

    var body: some View {
        if name == Brand.symbol {
            Brand.mark(size: size * 1.25)
        } else {
            Image(systemName: name)
                .font(.system(size: size, weight: .semibold))
        }
    }
}

/// System Settings-style rounded square icon.
struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        SymbolImage(name: symbol, size: size * 0.55)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    }
}

/// A settings row: coloured icon, title, optional subtitle, control on the right.
struct SettingRow<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension SettingRow where Trailing == EmptyView {
    init(symbol: String, color: Color, title: String, subtitle: String? = nil) {
        self.init(symbol: symbol, color: color, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// A settings row with a slider underneath the title.
struct SliderRow: View {
    let symbol: String
    let color: Color
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(format(value))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $value, in: range)
                    .controlSize(.small)
            }
        }
    }
}

/// A switch with no label, for the trailing side of a row.
struct RowSwitch: View {
    @Binding var isOn: Bool
    var small = false
    @Environment(\.isRenderingScreenshot) private var isRenderingScreenshot

    var body: some View {
        if isRenderingScreenshot {
            ScreenshotSwitch(isOn: isOn, small: small)
        } else {
            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(small ? .small : .regular)
        }
    }
}

private struct RenderingScreenshotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set while rendering README screenshots from a background process, where macOS
    /// draws switches in their inactive grey (see ScreenshotRenderer).
    var isRenderingScreenshot: Bool {
        get { self[RenderingScreenshotKey.self] }
        set { self[RenderingScreenshotKey.self] = newValue }
    }
}

/// A drawn stand-in with the system switch's size and shape, in its active colours.
private struct ScreenshotSwitch: View {
    let isOn: Bool
    let small: Bool

    var body: some View {
        let size = small ? CGSize(width: 44, height: 20) : CGSize(width: 54, height: 24)
        let knob = small ? CGSize(width: 26, height: 16) : CGSize(width: 32, height: 20)
        Capsule()
            .fill(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.12)))
            .frame(width: size.width, height: size.height)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
                    .frame(width: knob.width, height: knob.height)
                    .padding(.horizontal, 2)
            }
    }
}

/// Small capsule label.
struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// Rounded panel used in the menu bar panel.
struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The app's icon (Resources/AppIcon.icns).
struct AppIconView: View {
    var size: CGFloat = 64

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// An app's real icon at a given size.
struct AppIcon: View {
    let bundleID: String
    var size: CGFloat = 22

    var body: some View {
        Image(nsImage: AppCatalog.icon(for: bundleID))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}
