import SwiftUI
import AppKit
import AIMCore

struct DiagnosticsView: View {
    var model: AppModel

    private var codexBarMissing: Bool {
        model.state.diagnostics.contains { $0.status == .unavailable && $0.message.localizedCaseInsensitiveContains("codexbar") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionTitleRow(
                    title: "État des collecteurs",
                    trailing: "Dernier relevé : \(model.state.generatedAt.formatted(date: .abbreviated, time: .standard))"
                )

                SurfaceCard(padding: 0) {
                    VStack(spacing: 0) {
                        if model.state.diagnostics.isEmpty {
                            Text("Aucun diagnostic disponible. Lance une actualisation.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .padding(18)
                        } else {
                            ForEach(Array(model.state.diagnostics.enumerated()), id: \.element.id) { index, diag in
                                if index > 0 { Divider().opacity(0.5) }
                                diagnosticRow(diag)
                            }
                        }
                    }
                }

                if codexBarMissing {
                    SurfaceCard(accent: AIMPalette.healthy, padding: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 18))
                                .foregroundStyle(AIMPalette.healthy)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Optionnel : alimenter Claude & les offres web via CodexBar")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("AIM lit déjà agy, grok et ~/.codex/sessions nativement. Pour ajouter les abonnements Claude / Gemini Web, installe CodexBar :")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Text("brew install --cask codexbar")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .padding(.top, 2)
                            }
                            Spacer()
                            Button("Copier") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("brew install --cask codexbar", forType: .string)
                                model.statusMessage = "Commande `brew install --cask codexbar` copiée."
                            }
                            .buttonStyle(.aimGhost)
                            .controlSize(.small)
                        }
                    }
                }

                SurfaceCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitleRow(title: "Stockage local & Export Agent")
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Export JSON pour agents IA (sans secret) :")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(model.state.agentExportPath)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(AIMPalette.surplus)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button("Copier") { model.copyAgentExportPath() }
                                .buttonStyle(.aimGhost)
                                .controlSize(.small)
                            Button("Finder") { model.revealAgentExportInFinder() }
                                .buttonStyle(.aimGhost)
                                .controlSize(.small)
                        }
                        Divider().opacity(0.4)
                        Text("Base SQLite : \(AIMPaths.databasePath)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text(model.state.settings.keychainOnlySecrets
                             ? "Clés API : Trousseau macOS uniquement (`\(AIMVersion.keychainService)`). Variables d'environnement et fichiers `.env` ignorés. Aucune clé brute n'est jamais écrite dans SQLite ni dans `quotas.json`."
                             : "Clés API : Trousseau macOS (`\(AIMVersion.keychainService)`), puis en repli les variables d'environnement et le fichier `env` du dossier configuré (`\(model.state.settings.envDirectory)`), en lecture seule. Aucune clé brute n'est jamais écrite dans SQLite ni dans `quotas.json`.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
    }

    private func diagnosticRow(_ diag: CollectorDiagnostic) -> some View {
        HStack(alignment: .center, spacing: 12) {
            PillBadge(text: diag.status.label, color: AIMPalette.color(for: diag.status))
                .frame(width: 72, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(diag.name)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(diag.message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(diag.snapshotCount) compte\(diag.snapshotCount > 1 ? "s" : "")")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                Text("\(diag.durationMs) ms")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
