import Foundation
import AppKit
import Carbon
import ServiceManagement

enum LaunchAtLoginManager {
    static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static var isEnabled: Bool {
        guard isBundledApp else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    static var statusDescription: String {
        guard isBundledApp else { return "Disponible dans le bundle AIM.app installé." }
        switch SMAppService.mainApp.status {
        case .enabled:
            return "Activé dans Ouverture de session."
        case .requiresApproval:
            return "En attente d'autorisation dans Réglages Système › Ouverture."
        case .notRegistered:
            return "Désactivé."
        case .notFound:
            return "Service d'ouverture introuvable."
        @unknown default:
            return "État inconnu."
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        guard isBundledApp else { return "Installe AIM.app dans /Applications pour activer le lancement au démarrage." }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return "Lancement au démarrage : \(error.localizedDescription)"
        }
    }
}

/// Registers the global `Cmd + ;` hotkey via Carbon without requiring Accessibility permissions.
/// Resolves the physical keycode for `;` dynamically from the active macOS keyboard layout
/// (so it works identically on French AZERTY, US QWERTY, and other layouts).
@MainActor
final class GlobalHotkeyManager {
    static let shared = GlobalHotkeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var inputSourceObserver: NSObjectProtocol?
    private var isEnabled = false
    private var onTrigger: (() -> Void)?

    private let hotKeyID = EventHotKeyID(signature: 0x41494D4B, id: 1) // 'AIMK'

    private init() {}

    func configure(enabled: Bool, onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
        setEnabled(enabled)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            installHandlerIfNeeded()
            registerCurrentLayoutHotkey()
            observeInputSourceChangesIfNeeded()
        } else {
            unregisterHotkey()
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, _ in
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &id
            )
            if status == noErr, id.signature == 0x41494D4B, id.id == 1 {
                DispatchQueue.main.async {
                    GlobalHotkeyManager.shared.handleTriggered()
                }
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }

    private func handleTriggered() {
        guard isEnabled else { return }
        onTrigger?()
    }

    private func observeInputSourceChangesIfNeeded() {
        guard inputSourceObserver == nil else { return }
        inputSourceObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEnabled else { return }
                self.registerCurrentLayoutHotkey()
            }
        }
    }

    private func registerCurrentLayoutHotkey() {
        unregisterHotkey()
        let keyCode = Self.virtualKeyCode(for: ";") ?? UInt32(kVK_ANSI_Semicolon)
        RegisterEventHotKey(
            keyCode,
            UInt32(cmdKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func unregisterHotkey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    /// Scans the active keyboard layout's UCKeyboardLayout table to find the physical keycode
    /// that produces `target` unmodified (e.g. keycode 43 on French AZERTY, keycode 41 on US QWERTY).
    private static func virtualKeyCode(for target: String) -> UInt32? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let data = unsafeBitCast(rawPtr, to: CFData.self)
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())

        for code in 0..<128 {
            var deadKeyState: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length: Int = 0
            let status = UCKeyTranslate(
                layout,
                UInt16(code),
                UInt16(kUCKeyActionDown),
                0,
                keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                chars.count,
                &length,
                &chars
            )
            if status == noErr, length > 0 {
                let produced = String(utf16CodeUnits: chars, count: length)
                if produced == target {
                    return UInt32(code)
                }
            }
        }
        return nil
    }
}
