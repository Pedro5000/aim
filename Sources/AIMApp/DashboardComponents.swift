import AppKit
import SwiftUI
import AIMCore

struct RefreshAge: View {
    var model: AppModel
    var compact = false

    var body: some View {
        if model.isRefreshing {
            Text("Actualisation…")
        } else if let date = model.lastRefreshAt {
            TimelineView(.periodic(from: date, by: 60)) { context in
                let age = AIMFormat.relativeAge(from: date, now: context.date)
                Text(compact ? age : "Mis à jour \(age)")
                    .lineLimit(1)
                    .help(date.formatted(date: .abbreviated, time: .standard))
            }
        } else {
            Text("En attente du relevé")
        }
    }
}

struct CopyableIdentity: View {
    let label: String
    let value: String
    let isEmail: Bool
    @State private var hovered = false
    @State private var copied = false
    @FocusState private var focused: Bool

    init(_ label: String, id: String) {
        self.label = label
        self.value = id
        self.isEmail = false
    }

    init(email: String) {
        self.label = email
        self.value = email
        self.isEmail = true
    }

    var body: some View {
        HStack(spacing: 3) {
            Text(verbatim: label)
                .fixedSize(horizontal: false, vertical: true)
            if !value.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(value, forType: .string)
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(copied ? AIMPalette.surplus : Color.secondary)
                        .frame(width: 15, height: 15)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focused)
                .opacity(hovered || copied || focused ? 1 : 0)
                .accessibilityLabel(copied ? "Copié" : (isEmail ? "Copier l’adresse e-mail" : "Copier l’identifiant"))
                .accessibilityValue(value)
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.3))
                    if !Task.isCancelled { copied = false }
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .help(copied ? "Copié" : "Copier \(isEmail ? "l’adresse" : "l’identifiant") · \(value)")
    }
}

/// Keep pointer changes local to the row scrolling underneath the cursor.
struct HoverRow<Content: View>: View {
    @State private var hovered = false
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        content(hovered)
            .onHover { hovered = $0 }
    }
}

/// Each row adopts its tallest card, including when a long identity needs another line.
struct AccountGrid: Layout {
    private let spacing: CGFloat = 14

    struct Measurements {
        let availableWidth: CGFloat
        let columns: Int
        let width: CGFloat
        let heights: [CGFloat]
    }

    func makeCache(subviews: Subviews) -> Measurements? { nil }

    private func measurements(width: CGFloat, subviews: Subviews, cache: inout Measurements?) -> Measurements {
        if let cached = cache, cached.availableWidth == width { return cached }
        let columns = max(1, Int(min(CGFloat(subviews.count), (width + spacing) / (310 + spacing))))
        let cell = min(520, max(0, (width + spacing) / CGFloat(columns) - spacing))
        let heights = stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)].map {
                $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height
            }.max() ?? 0
        }
        let result = Measurements(availableWidth: width, columns: columns, width: cell, heights: heights)
        cache = result
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Measurements?) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 520
        let grid = measurements(width: width, subviews: subviews, cache: &cache)
        return CGSize(width: width, height: grid.heights.reduce(0, +) + CGFloat(max(0, grid.heights.count - 1)) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Measurements?) {
        let grid = measurements(width: bounds.width, subviews: subviews, cache: &cache)
        var y = bounds.minY
        for (index, view) in subviews.enumerated() {
            let column = index % grid.columns
            let height = grid.heights[index / grid.columns]
            view.place(at: CGPoint(x: bounds.minX + CGFloat(column) * (grid.width + spacing), y: y),
                       anchor: .topLeading, proposal: ProposedViewSize(width: grid.width, height: height))
            if column == grid.columns - 1 { y += height + spacing }
        }
    }
}
