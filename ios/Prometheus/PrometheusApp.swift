import SwiftUI
import Combine
import CoreText

@main
struct PrometheusApp: App {
    @UIApplicationDelegateAdaptor(ReminderDelegate.self) private var reminderDelegate
    init() {
        if let url = Bundle.main.url(forResource: "Archivo-Variable", withExtension: "ttf", subdirectory: "Fonts") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            PrometheusRootView()
        }
    }
}

private enum PrometheusTab: String, CaseIterable, Identifiable {
    case today = "Today"
    case mind = "Mind"
    case body = "Body"
    case soul = "Soul"
    case hero = "Hero"

    var id: Self { self }

}

enum Palette {
    static let bone = Color(red: 236 / 255, green: 232 / 255, blue: 225 / 255)
    static let paper = Color(red: 251 / 255, green: 250 / 255, blue: 247 / 255)
    static let ink = Color(red: 23 / 255, green: 23 / 255, blue: 26 / 255)
    static let charcoal = Color(red: 42 / 255, green: 42 / 255, blue: 46 / 255)
    static let muted = Color(red: 111 / 255, green: 106 / 255, blue: 99 / 255)
    static let stone = Color(red: 217 / 255, green: 212 / 255, blue: 204 / 255)
    static func pillar(_ name: String?) -> Color {
        switch name {
        case "mind": Color(hex: "#2F5BEA")
        case "body": ember
        case "soul": Color(hex: "#FFB000")
        default: stone
        }
    }
    static let ember = Color(red: 255 / 255, green: 74 / 255, blue: 28 / 255)
}

private struct PrometheusRootView: View {
    @State private var log = NativeLog()
    @State private var selection: PrometheusTab = .today
    @State private var hidesTabs = false
    /// The tabs already in the black journal look.
    private var isBlack: Bool { [.today, .mind, .body, .soul].contains(selection) }
    /// The app day rolls at 4 AM. Rebuild the screens when it does, even if the app stays open.
    @State private var appDay = BodyDate.today
    @Environment(\.scenePhase) private var scenePhase
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private func checkRollover() {
        let day = BodyDate.today
        guard day != appDay else { return }
        log.reload()
        appDay = day
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Group {
                if selection == .today {
                    NativeTodayView(log: log, hidesTabs: $hidesTabs.animation(.deck))
                } else if selection == .mind {
                    NativeMindView(log: log, hidesTabs: $hidesTabs.animation(.deck))
                } else if selection == .body {
                    NativeBodyView(log: log, hidesTabs: $hidesTabs.animation(.deck))
                } else if selection == .soul {
                    NativeSoulView(log: log)
                } else {
                    // Screens never scroll: each tab fits the space above the tab bar, and its one big
                    // element (figure, wheel, sky, flame) takes whatever height is left. Panels may scroll.
                    VStack(alignment: .leading, spacing: Spacing.block) {
                            NativeHeroView(log: log)
                        }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, Spacing.block)
                    .frame(maxWidth: .infinity)
                }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Each page carries its own ground along the rail.
                .background((isBlack ? Journal.ink : Palette.bone).ignoresSafeArea())
                .id(selection).transition(.deckTab)
            }
            .foregroundStyle(Palette.ink)
            .background((isBlack ? Journal.ink : Palette.bone).ignoresSafeArea())
            .preferredColorScheme(isBlack ? .dark : nil)
            .stackToast(bottom: 64)
            .safeAreaInset(edge: .bottom, spacing: 0) { if !hidesTabs { tabBar.transition(.move(edge: .bottom)) } }
            .toolbar(.hidden, for: .navigationBar)
            .id(appDay)
            .onChange(of: selection) { _, _ in log.reload() }
            .onChange(of: scenePhase) { _, phase in
                // Reload too: a mood tapped on a notification is saved while the app is in the background.
                if phase == .active { log.reload(); checkRollover(); Task { await Health.sync(log) } }
            }
            .onReceive(clock) { _ in checkRollover() }
            .task { Reminders.followBedtime(log) }
            #if DEBUG
            // Simulator checks: launch with -mind, -body or -soul to land on that tab.
            .task { if UserDefaults.standard.string(forKey: "mind") != nil { selection = .mind } }
            .task { if UserDefaults.standard.string(forKey: "body") != nil { selection = .body } }
            .task { if UserDefaults.standard.string(forKey: "soul") != nil { selection = .soul } }
            .modifier(SmallPagePreview(log: log))
            #endif
            .alert("Could not save or load data", isPresented: Binding(get: { log.error != nil }, set: { if !$0 { log.error = nil } })) {
                Button("OK") { log.error = nil }
            } message: { Text(log.error ?? "") }
        }
        .font(.prometheusBody)
    }

    /// Shapes only: the tab you're on is filled.
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PrometheusTab.allCases) { tab in
                let on = selection == tab, shape = PillarShape(tab.rawValue.lowercased())
                Button {
                    let tabs = PrometheusTab.allCases
                    Deck.tabForward = tabs.firstIndex(of: tab)! > tabs.firstIndex(of: selection)!
                    withAnimation(.deck) { selection = tab }
                } label: {
                    shape.fill(on ? Journal.bone : .clear)
                        .overlay(shape.stroke(on ? Journal.bone : Journal.muted, style: StrokeStyle(lineWidth: 1.7, lineJoin: .round)))
                        .frame(width: 26, height: 26)
                        .frame(maxWidth: .infinity, minHeight: 49).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.rawValue)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: 488).frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: "#1C1C1C")).frame(height: 1) }
        .background(Journal.ink.ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}

/// Archivo variable font (wght 100–900, wdth 62–125), set by axis like the prototype's CSS.
enum Archivo {
    private static let postScriptName = "Archivo-SemiBold" // the variable font's default instance
    private static let weightAxis = 0x7767_6874 as NSNumber // 'wght'
    private static let widthAxis = 0x7764_7468 as NSNumber  // 'wdth'

    static func uiFont(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100) -> UIFont {
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: postScriptName,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [weightAxis: weight, widthAxis: width]
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// Scales with Dynamic Type through UIFontMetrics. Every size snaps to the 4-size scale.
    static func font(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100, relativeTo style: UIFont.TextStyle = .body) -> Font {
        Font(UIFontMetrics(forTextStyle: style).scaledFont(for: uiFont(TypeScale.snap(size), weight: weight, width: width)))
    }

    /// Display: heavy and condensed (prototype: 800, 62%).
    static func display(_ size: CGFloat, relativeTo style: UIFont.TextStyle = .largeTitle) -> Font {
        font(size, weight: 800, width: 62, relativeTo: style)
    }
}

/// The app's only four text sizes. Weight, width and caps carry the rest of the hierarchy.
enum TypeScale {
    static let big: CGFloat = 56
    static let heading: CGFloat = 32
    static let body: CGFloat = 17
    static let small: CGFloat = 13

    /// Snap any requested size onto the scale.
    static func snap(_ size: CGFloat) -> CGFloat {
        size < 15 ? small : size < 24 ? body : size < 44 ? heading : big
    }
}

/// Shared spacing: between blocks, inside cards, between lines of text in a card.
enum Spacing {
    static let block: CGFloat = 12
    static let card: CGFloat = 16
    static let text: CGFloat = 8
}

extension Font {
    static var prometheusTitle: Font { Archivo.display(TypeScale.big) }
    static var prometheusHeading: Font { Archivo.display(TypeScale.heading, relativeTo: .title1) }
    static var prometheusLabel: Font { Archivo.font(TypeScale.small, weight: 600, width: 87, relativeTo: .caption1) }
    static var prometheusBody: Font { Archivo.font(TypeScale.body) }
    static var prometheusHeadline: Font { prometheusBodySemibold }
    static var prometheusBodySemibold: Font { Archivo.font(TypeScale.body, weight: 600) }
    static var prometheusBodyBold: Font { Archivo.font(TypeScale.body, weight: 700) }
    static var prometheusSmall: Font { Archivo.font(TypeScale.small, relativeTo: .subheadline) }
    static var prometheusSmallSemibold: Font { Archivo.font(TypeScale.small, weight: 600, relativeTo: .subheadline) }
    static var prometheusSmallBold: Font { Archivo.font(TypeScale.small, weight: 700, relativeTo: .subheadline) }
    static var prometheusCaption: Font { Archivo.font(TypeScale.small, relativeTo: .caption1) }
    static var prometheusCaptionBold: Font { Archivo.font(TypeScale.small, weight: 700, relativeTo: .caption1) }

    /// Archivo at a snapped scale size; replaces ad-hoc `.system(size:)` text.
    static func prometheus(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let w: CGFloat = switch weight {
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
        return Archivo.font(size, weight: w, relativeTo: size < 15 ? .caption1 : .body)
    }
}

extension View {
    /// The last card on Soul and Hero: full width, ink, running down under the tab bar.
    /// It takes whatever height is left above the bar (the root pins the page to at least the
    /// visible height), and its fill carries on under the bar to the bottom edge.
    func bleedCard() -> some View {
        self.padding(.horizontal, Spacing.card).padding(.top, Spacing.card)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .layoutPriority(-1)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                    .fill(Palette.ink).padding(.horizontal, -16).padding(.bottom, -1000)
            }
    }
}

struct PrometheusPill: ButtonStyle {
    var fill = Palette.ink
    var ink = Color.white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.prometheusBodyBold)
            .foregroundStyle(ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(fill.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
    }
}

struct PrometheusTile: ButtonStyle {
    var selected = false
    var fill: Color = Palette.ink
    var ink: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.prometheusBodySemibold)
            .foregroundStyle(selected ? ink : Palette.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background((selected ? fill : Palette.bone).opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 8))
    }
}
