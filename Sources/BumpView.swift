import SwiftUI

@Observable final class BumpState {
    var expanded = false
}

struct BumpView: View {
    static let expandedSize = CGSize(width: 300, height: 380)
    static let collapsedSize = CGSize(width: 5, height: 120)

    let edge: Edge
    let state: BumpState

    var body: some View {
        let size = state.expanded ? Self.expandedSize : Self.collapsedSize
        let r: CGFloat = 24
        let shape = edge == .left
            ? UnevenRoundedRectangle(bottomTrailingRadius: r, topTrailingRadius: r)
            : UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r)

        VStack(spacing: 12) {
            if state.expanded {
                Text(edge == .left ? "Controls" : "Agents")
                    .font(.headline)
                if edge == .right {
                    Button("Quit BsideNotch") { NSApp.terminate(nil) }
                }
            }
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .background(.black, in: shape)
        .clipShape(shape)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .left ? .leading : .trailing)
    }
}
