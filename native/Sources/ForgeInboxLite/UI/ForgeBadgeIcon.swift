import SwiftUI

struct ForgeBadgeIcon: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [ForgeTheme.primary, ForgeTheme.accent],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)

            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: max(size * 0.42, 10), weight: .semibold))
                .foregroundStyle(.white)
        }
        .shadow(color: ForgeTheme.primary.opacity(0.35), radius: 10, x: 0, y: 2)
    }
}
