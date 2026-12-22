import SwiftUI

/// 取不到的东西的占位：一个图标、一行说明，底下的小字写名字。
struct AttachmentPlaceholder: View {
    let icon: String
    let title: String
    var detail: String? = nil
    let style: ReaderStyle

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title2)
            Text(title)
                .font(.callout)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(style.theme.secondary)
        .padding(.vertical, 18)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 120)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
    }
}
