import SwiftUI
import AIMCore

/// "What should I use now": balances that would be lost first, ordered by deadline,
/// then the remaining capacity worth using.
struct ActionQueueView: View {
    var model: AppModel
    var family: ProviderFamily? = nil
    var onOpenAPIKeys: () -> Void

    private var actions: [UsageAction] {
        UsageActionEngine.actions(in: model.state, family: family, now: Date())
    }

    var body: some View {
        let (urgent, suggestions) = actions.recommendationGroups

        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(
                title: "À utiliser maintenant",
                trailing: urgent.isEmpty ? "Aucune urgence" : "\(urgent.count) à risque"
            )

            if !urgent.isEmpty || !suggestions.isEmpty {
                SurfaceCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(urgent) { action in
                            row(action)
                            if action.id != urgent.last?.id || !suggestions.isEmpty { divider }
                        }
                        if !suggestions.isEmpty {
                            SuggestionDisclosure(count: suggestions.count) {
                                ForEach(suggestions) { action in
                                    divider
                                    row(action)
                                }
                            }
                            .id(family)
                        }
                    }
                }
            }
        }
    }

    private var divider: some View { Divider().opacity(0.4) }

    private func row(_ action: UsageAction) -> some View {
        let color = AIMPalette.color(for: action.risk)
        let account = accountID(for: action).flatMap { id in model.state.activeAccounts.first { $0.accountID == id } }
        let opportunity = action.opportunityID.flatMap { id in model.state.opportunities.first { $0.id == id } }

        return HStack(alignment: .center, spacing: 12) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(color)
                .frame(width: 3)
                .frame(maxHeight: .infinity)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(action.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(action.resource)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(action.amount)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(action.risk == .imminent ? AIMPalette.critical : Color.primary)
                    Text("restants")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    if !action.notes.isEmpty {
                        Text("· " + action.notes.joined(separator: " · "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let task = action.taskTitle {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Tâche prête · \(task)")
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                PillBadge(text: action.statusLabel, color: color, filled: action.risk == .imminent)
                if let deadline = action.deadline {
                    LiveDeadlineText(date: deadline, prefix: action.deadlineIsEstimated ? "≈ " : "")
                        .font(.system(size: 11, weight: action.risk.isUrgent ? .semibold : .regular))
                        .foregroundStyle(action.risk == .imminent ? AIMPalette.critical : .secondary)
                        .lineLimit(1)
                }
            }
            .fixedSize()

            HStack(spacing: 6) {
                if let opportunity {
                    Button {
                        model.launchOpportunity(opportunity)
                    } label: {
                        Image(systemName: "text.badge.plus")
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                    .help("Préparer la session avec la tâche « \(action.taskTitle ?? "") »")
                }
                primaryButton(action, account: account)
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func primaryButton(_ action: UsageAction, account: AccountReport?) -> some View {
        let tint = account.map { AIMPalette.providerColor(for: $0.provider) } ?? AIMPalette.consoleBlue
        switch action.target {
        case .launch(let accountID):
            Button {
                model.launchDirectly(accountID: accountID)
            } label: {
                Label(account?.launchURL != nil ? "Ouvrir" : "Lancer",
                      systemImage: account?.launchURL != nil ? "arrow.up.right.square" : "terminal")
            }
            .buttonStyle(AIMButtonStyle(kind: action.risk.isUrgent ? .prominent : .tinted))
            .tint(tint)
            .controlSize(.small)
            .help("Lancer \(action.title) avec son profil")
        case .openDuet:
            Button {
                if let account { model.openClaudeDuet(for: account) }
            } label: {
                Label("Ouvrir Duet", systemImage: "sparkles")
            }
            .buttonStyle(AIMButtonStyle(kind: action.risk.isUrgent ? .prominent : .tinted))
            .tint(AIMPalette.anthropic)
            .controlSize(.small)
        case .openAPICredits:
            Button(action: onOpenAPIKeys) {
                Label("Voir les clés", systemImage: "key.horizontal")
            }
            .buttonStyle(.aimTinted)
            .tint(AIMPalette.consoleBlue)
            .controlSize(.small)
        }
    }

    private func accountID(for action: UsageAction) -> String? {
        switch action.target {
        case .launch(let id), .openDuet(let id): return id
        case .openAPICredits: return nil
        }
    }
}

/// Keep the control at the same screen position and reuse the measured rows on each toggle.
private struct SuggestionDisclosure<Rows: View>: View {
    let count: Int
    @ViewBuilder var rows: () -> Rows
    @State private var showAll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { showAll.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text(showAll ? "Masquer les suggestions" : "Voir \(count) suggestion\(count > 1 ? "s" : "")")
                        .font(.system(size: 11.5, weight: .semibold))
                        .contentTransition(.identity)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .rotationEffect(.degrees(showAll ? 180 : 0))
                }
                .foregroundStyle(AIMPalette.consoleBlue)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showAll ? "Déplié" : "Replié")

            VStack(spacing: 0, content: rows)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: showAll ? nil : 0, alignment: .top)
                .clipped()
                .allowsHitTesting(showAll)
                .accessibilityHidden(!showAll)
                .disabled(!showAll)
        }
    }
}
