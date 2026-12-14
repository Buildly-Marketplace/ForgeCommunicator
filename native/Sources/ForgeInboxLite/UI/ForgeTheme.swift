import SwiftUI

enum ForgeTheme {
    static let primary = Color(red: 0.231, green: 0.510, blue: 0.965)
    static let accent = Color(red: 0.659, green: 0.333, blue: 0.969)
    static let cyan = Color(red: 0.055, green: 0.647, blue: 0.914)

    static let dark950 = Color(red: 0.020, green: 0.051, blue: 0.102)
    static let dark900 = Color(red: 0.039, green: 0.086, blue: 0.157)
    static let dark800 = Color(red: 0.059, green: 0.090, blue: 0.165)
    static let dark700 = Color(red: 0.102, green: 0.153, blue: 0.267)

    static let glassBorder = Color.white.opacity(0.10)
    static let glassFill = Color.white.opacity(0.04)

    static let shellGradient = LinearGradient(
        colors: [dark900, dark700, dark800],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
