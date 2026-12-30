import SwiftUI
import AIMCore

@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater()
    private static let releases = "https://github.com/Pedro5000/aim/releases"
    private let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    private var available: AppRelease?
    private var phase: String?
    private var checked = false
    private(set) var error: String?

    var busy: Bool { phase != nil }
    var title: String {
        if let phase { return phase }
        if error != nil { return "Réessayer la mise à jour" }
        if let available { return "Installer AIM \(available.version)" }
        return checked ? "AIM \(current) à jour" : "Mettre à jour AIM"
    }
    var symbol: String {
        if error != nil { return "exclamationmark.triangle" }
        if available != nil { return "arrow.down.circle.fill" }
        return checked ? "checkmark.circle" : "arrow.down.circle"
    }
    var detail: String {
        error ?? "AIM \(current) · Vérifier, installer la dernière version si disponible et relancer AIM"
    }

    func run(install: Bool) async {
        guard !busy, let local = AppRelease(current) else { return }
        error = nil
        defer { phase = nil }
        do {
            phase = "Vérification…"
            let url = URL(string: Self.releases + "/latest/download/version.txt")!
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let remote = AppRelease(String(decoding: data, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw URLError(.badServerResponse)
            }
            checked = install
            available = remote > local ? remote : nil
            guard install, let available else { return }
            phase = "Téléchargement…"
            let asset = URL(string: Self.releases + "/download/v\(available.version)/AIM.dmg")!
            let (image, result) = try await URLSession.shared.download(from: asset)
            defer { try? FileManager.default.removeItem(at: image) }
            guard (result as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            phase = "Installation…"
            let app = Bundle.main.bundleURL
            let staged = try await Task.detached {
                try UpdateInstaller.stage(image, version: available.version, destination: app)
            }.value
            let folder = staged.deletingLastPathComponent()
            do {
                try AppRelease.exchange(staged, app)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
            do {
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
                try? FileManager.default.removeItem(at: folder)
                NSApp.terminate(nil)
            } catch {
                try AppRelease.exchange(staged, app)
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        } catch {
            if install { self.error = error.localizedDescription }
        }
    }
}

enum UpdateInstaller {
    private static let signer = #"anchor = H"8B933A24791E7166C3A17C9D87D1ABAAF24B20ED""#

    static func stage(_ download: URL, version: String, destination: URL) throws -> URL {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temp) }
        let dmg = temp.appendingPathComponent("AIM.dmg")
        try fm.moveItem(at: download, to: dmg)
        try run("/usr/bin/codesign", ["--verify", "--strict", "-R=" + signer, dmg.path])
        let mount = temp.appendingPathComponent("volume")
        try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-mountpoint", mount.path, dmg.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", mount.path]) }

        // Keep both bundles on the same volume for the atomic exchange.
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                appropriateFor: destination, create: true)
        let staged = folder.appendingPathComponent("AIM.app")
        do {
            try run("/usr/bin/ditto", [mount.appendingPathComponent("AIM.app").path, staged.path])
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict",
                "-R=" + signer + #" and identifier "com.aim.monitor""#, staged.path])
            let plist = staged.appendingPathComponent("Contents/Info.plist")
            guard let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any],
                  info["CFBundleShortVersionString"] as? String == version,
                  fm.isExecutableFile(atPath: staged.appendingPathComponent("Contents/MacOS/AIM").path) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return staged
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    }
}

@MainActor
struct UpdateButton: View {
    var compact = false
    private let updater = AppUpdater.shared

    var body: some View {
        Button {
            Task { await updater.run(install: true) }
        } label: {
            HStack(spacing: 5) {
                if updater.busy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: updater.symbol)
                }
                if !compact { Text(updater.title) }
            }
            .frame(minWidth: 24, minHeight: 24)
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .disabled(updater.busy)
        .accessibilityLabel(updater.title)
        .help(updater.detail)
    }
}
