import SwiftUI

struct ForgeHeaderBar: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            ForgeBadgeIcon(size: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            LinearGradient(
                colors: [ForgeTheme.dark800.opacity(0.9), ForgeTheme.dark900.opacity(0.8)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay(Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1), alignment: .bottom)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
