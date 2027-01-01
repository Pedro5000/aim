import AIMCore
import SwiftUI

enum ProviderIcon {
    case family(ProviderFamily)
    case account(ProviderKind)
    case pool(String)
    case symbol(String)

    private enum Logo: String, CaseIterable {
        case anthropic, google, openai, xai, elevenlabs, mammouth, cursor

        static func forFamily(_ family: ProviderFamily) -> Logo? {
            switch family {
            case .anthropic: return .anthropic
            case .gemini: return .google
            case .openai: return .openai
            case .xai: return .xai
            case .other: return nil
            }
        }

        @MainActor static let images: [Logo: NSImage] = {
            let resources = Bundle.main.bundleURL.pathExtension == "app"
                ? Bundle.main.resourceURL
                : URL(fileURLWithPath: "Resources", isDirectory: true)
            guard let directory = resources?.appendingPathComponent("ProviderLogos") else { return [:] }
            var images: [Logo: NSImage] = [:]
            for logo in allCases {
                images[logo] = NSImage(contentsOf: directory.appendingPathComponent(logo.rawValue + ".svg"))
            }
            return images
        }()
    }

    private var artwork: (logo: Logo?, fallback: String) {
        switch self {
        case .family(let family):
            return (.forFamily(family), family.symbolName)
        case .account(let provider):
            let logo: Logo? = switch provider {
            case .elevenLabs: .elevenlabs
            case .mammouth: .mammouth
            case .cursor: .cursor
            default: .forFamily(provider.family)
            }
            return (logo, provider.symbolName)
        case .pool(let name):
            let family = ProviderFamily.allCases.first { $0.matches(poolFamily: name) } ?? .other
            return (.forFamily(family), "key.fill")
        case .symbol(let name):
            return (nil, name)
        }
    }

    @MainActor @ViewBuilder
    func image(size: CGFloat) -> some View {
        let (logo, fallback) = artwork
        if let logo, let image = Logo.images[logo] {
            Image(nsImage: image)
                .renderingMode(logo == .google || logo == .mammouth ? .original : .template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(logo == .anthropic ? AIMPalette.anthropic : Color.primary)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: fallback)
        }
    }
}
