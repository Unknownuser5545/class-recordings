import SwiftUI

/// The class-recordings website.
enum Links {
    static let website = URL(string: "https://unknownuser5545.github.io/class-recordings/")!
}

/// Colour palettes. The one in use is picked in Settings (see `ThemeStore`).
/// Each palette is six shades, darkest to lightest (from Ahmed's palette image),
/// except `zainabGreen`, which is the original look (dark with green, from the website).
struct Palette: Identifiable, Equatable {
    var id: String { name }
    var name: String
    var bg: UInt32          // app background
    var deep: UInt32        // glows, tracks, borders
    var mid: UInt32         // background glow highlights
    var fill: UInt32        // filled buttons with white text on them
    var accent: UInt32      // icons, strokes, highlighted text
    var text: UInt32        // main text
    var muted: UInt32       // secondary text

    /// In the order shown in Settings.
    static let all = [burgundyRose, smokyLavender, warmMocha, forestOlive, midnightSlate, zainabGreen]

    static let burgundyRose = Palette(name: "Burgundy Rose", bg: 0x1D1015, deep: 0x421B29, mid: 0x702B40,
                                      fill: 0xA64C61, accent: 0xD28B96, text: 0xF1DDE0, muted: 0xB8A0A5)
    static let smokyLavender = Palette(name: "Smoky Lavender", bg: 0x17151C, deep: 0x292531, mid: 0x45404F,
                                       fill: 0x716879, accent: 0xAAA2B3, text: 0xE2DDE7, muted: 0xA39CAB)
    static let warmMocha = Palette(name: "Warm Mocha", bg: 0x211B1A, deep: 0x382A28, mid: 0x60433D,
                                   fill: 0x916B60, accent: 0xC1A094, text: 0xE8D8CE, muted: 0xB0A196)
    static let forestOlive = Palette(name: "Forest & Olive", bg: 0x17251F, deep: 0x344B3A, mid: 0x65745A,
                                     fill: 0x65745A, accent: 0xD6C99A, text: 0xF1EBDD, muted: 0xB3AE96)
    static let midnightSlate = Palette(name: "Midnight Slate", bg: 0x111522, deep: 0x1E263B, mid: 0x303D59,
                                       fill: 0x536684, accent: 0x98A9C4, text: 0xDCE3EF, muted: 0x98A2B3)
    /// The look before 1.7: near-black with the website's green.
    static let zainabGreen = Palette(name: "Zainab Green", bg: 0x0C0D10, deep: 0x0B1F18, mid: 0x0D3324,
                                     fill: 0x00D179, accent: 0x00D179, text: 0xF2F3F5, muted: 0x9AA0AA)
}

/// The colours the user picked in Settings (Burgundy Rose until they change it).
@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var palette: Palette {
        didSet { UserDefaults.standard.set(palette.name, forKey: "palette") }
    }
    private init() {
        let saved = UserDefaults.standard.string(forKey: "palette")
        palette = Palette.all.first { $0.name == saved } ?? .burgundyRose
    }
}

@MainActor
enum Theme {
    private static var p: Palette { ThemeStore.shared.palette }
    static var bg: Color { Color(hex: p.bg) }
    static var text: Color { Color(hex: p.text) }
    static var muted: Color { Color(hex: p.muted) }
    static var accent: Color { Color(hex: p.accent) }
    static var fill: Color { Color(hex: p.fill) }
    static var deep: Color { Color(hex: p.deep) }
    static var mid: Color { Color(hex: p.mid) }
    static var track: Color { Color(hex: p.deep).opacity(0.9) }
    static let danger = Color(hex: 0xFF6B6B)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Liquid Glass card used for every row. Tinted with the palette's fill colour when it's the one playing.
struct CardStyle: ViewModifier {
    var highlighted = false
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .glassEffect(highlighted ? .regular.tint(Theme.fill.opacity(0.3)).interactive() : .regular.interactive(),
                         in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    func card(highlighted: Bool = false) -> some View { modifier(CardStyle(highlighted: highlighted)) }
}

/// Dark background with soft glows in the palette's colours, so the glass has something to refract.
struct GlassBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.6, 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                Theme.deep, Theme.bg, Theme.deep.opacity(0.8),
                Theme.bg, Theme.mid.opacity(0.35), Theme.bg,
                Theme.deep.opacity(0.7), Theme.bg, Theme.mid.opacity(0.6),
            ])
            .opacity(0.9)
        }
        .ignoresSafeArea()
    }
}

/// Little animated equaliser shown on the recording that's playing.
struct EqBars: View {
    var animating: Bool
    @State private var phase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let animating = animating && !reduceMotion          // Reduce Motion: still bars
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 1).fill(Theme.accent)
                    .frame(width: 3, height: animating ? (phase ? [12, 5, 9][i] : [4, 11, 6][i]) : 4)
            }
        }
        .frame(height: 12, alignment: .bottom)
        .animation(animating ? .easeInOut(duration: 0.45).repeatForever(autoreverses: true) : .default, value: phase)
        .onAppear { phase = true }
    }
}

extension View {
    /// SF Symbols already nudge play.fill a little right, but its weight still sits left of
    /// centre in a round button. This moves a play triangle right by the rest (5.5% of its point
    /// size) so it looks centred. Pause and stop are symmetrical and stay put.
    func opticallyCentred(play: Bool, size: CGFloat) -> some View {
        offset(x: play ? size * 0.055 : 0)
            .animation(.snappy(duration: 0.25), value: play)
    }
}
