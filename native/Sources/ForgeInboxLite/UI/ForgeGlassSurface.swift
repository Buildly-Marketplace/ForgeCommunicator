import SwiftUI

struct ForgeGlassSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(0.35))
            .background(ForgeTheme.glassFill)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(ForgeTheme.glassBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

extension View {
    func forgeGlassSurface() -> some View {
        modifier(ForgeGlassSurface())
    }
}
