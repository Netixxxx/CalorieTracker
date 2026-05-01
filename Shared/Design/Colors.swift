import SwiftUI

// MARK: - Semantic colors

extension Color {
    // Macro nutrients (vivid)
    static let ctCalories  = Color(hex: "#FF3B5C")
    static let ctProtein   = Color(hex: "#30D158")
    static let ctFat       = Color(hex: "#FF9F0A")
    static let ctCarbs     = Color(hex: "#0A84FF")
    static let ctActivity  = Color(hex: "#FF6B35")

    // Brand accent
    static let ctAccent    = Color(hex: "#1D9E75")

    // Semantic states
    static let ctDeficit   = Color(hex: "#30D158")
    static let ctSurplus   = Color(hex: "#FF453A")

    // Hero gradient stops
    static let ctHero1     = Color(hex: "#0D2118")
    static let ctHero2     = Color(hex: "#1C4532")

    // Legacy compatibility
    static let ctCardBackground = Color("CardBackground")

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Design tokens

enum CT {
    enum Corner {
        static let hero:    CGFloat = 28
        static let card:    CGFloat = 20
        static let section: CGFloat = 16
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }
}

// MARK: - Gradients

extension LinearGradient {
    static let ctHero = LinearGradient(
        colors: [Color.ctHero1, Color.ctHero2],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - View modifiers

extension View {
    /// Standard card: .regularMaterial + corner 20
    func ctCard() -> some View {
        self
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: CT.Corner.card))
            #if os(iOS)
            .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
            #endif
    }

    /// Hero card: dark green gradient + corner 28 + stronger shadow on iOS
    func ctHeroCard() -> some View {
        self
            .background(LinearGradient.ctHero)
            .clipShape(RoundedRectangle(cornerRadius: CT.Corner.hero))
            #if os(iOS)
            .shadow(color: Color.ctHero1.opacity(0.45), radius: 24, x: 0, y: 10)
            #endif
    }

    /// Section card: system background + corner 16 + subtle shadow on iOS
    func ctSectionCard() -> some View {
        self
            #if os(macOS)
            .background(Color(nsColor: .controlBackgroundColor))
            #else
            .background(Color(uiColor: .systemBackground))
            #endif
            .clipShape(RoundedRectangle(cornerRadius: CT.Corner.section))
            #if os(iOS)
            .shadow(color: .black.opacity(0.05), radius: 6, x: 0, y: 1)
            #endif
    }
}
