import SwiftUI

/// An icon with a small caption underneath, used in the tool rows so every tool is named.
struct ToolIconLabel: View {
    let symbol: String
    let caption: String
    var selected = false
    var width: CGFloat = 44

    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: symbol).font(.system(size: 13))
            Text(caption).font(.system(size: 9)).lineLimit(1)
        }
        .frame(width: width, height: 36)
        .background(selected ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }
}
