import AppKit
import AVFoundation
import CoreAudioKit
import Foundation
import LumaAudio

@MainActor
private final class AUv3PanelCloseDelegate: NSObject, NSWindowDelegate {
    let onClose: @MainActor () -> Void

    init(onClose: @escaping @MainActor () -> Void) {
        self.onClose = onClose
    }

    func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            onClose()
        }
    }
}

@MainActor
public final class AUv3WindowHost {
    private var openPanels: [String: NSPanel] = [:]
    private var retainedUnits: [String: AVAudioUnit] = [:]
    private var delegates: [String: AUv3PanelCloseDelegate] = [:]

    public init() {}

    public func openPluginWindow(
        componentDescription: AudioComponentDescription,
        title: String,
        onError: ((String) -> Void)? = nil
    ) {
        let key = "\(componentDescription.componentType)-\(componentDescription.componentSubType)-\(componentDescription.componentManufacturer)"
        if let existing = openPanels[key], existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        Task {
            do {
                let unit = try await AVAudioUnit.instantiate(with: componentDescription, options: [])
                await presentWindow(unit: unit, key: key, title: title, onStateChanged: nil)
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    /// Presents a floating Cocoa UI window bound directly to a live track insert `AVAudioUnit` (or restores serialized state) and persists fullState on close.
    public func openLivePluginWindow(
        unit: AVAudioUnit,
        key: String,
        title: String,
        onStateChanged: @escaping @MainActor (String) -> Void,
        onError: ((String) -> Void)? = nil
    ) {
        if let existing = openPanels[key], existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        Task {
            await presentWindow(unit: unit, key: key, title: title, onStateChanged: onStateChanged)
        }
    }

    public func captureState(forKey key: String) -> String? {
        guard let unit = retainedUnits[key] else { return nil }
        return AudioOfflineMixer.serializeFullState(of: unit)
    }

    private func presentWindow(
        unit: AVAudioUnit,
        key: String,
        title: String,
        onStateChanged: (@MainActor (String) -> Void)?
    ) async {
        retainedUnits[key] = unit

        let customVC: NSViewController? = await withCheckedContinuation { cont in
            unit.auAudioUnit.requestViewController { vc in
                cont.resume(returning: vc)
            }
        }
        let rootVC: NSViewController
        if let customVC {
            rootVC = customVC
        } else {
            let generic = AUGenericViewController()
            generic.auAudioUnit = unit.auAudioUnit
            rootVC = generic
        }

        let preferred = rootVC.preferredContentSize
        let w = preferred.width > 120 ? preferred.width : 540
        let h = preferred.height > 120 ? preferred.height : 360

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "\(title) · AUv3"
        panel.contentViewController = rootVC
        panel.isReleasedWhenClosed = false
        if let onStateChanged {
            let del = AUv3PanelCloseDelegate { [weak unit] in
                guard let unit, let b64 = AudioOfflineMixer.serializeFullState(of: unit) else { return }
                onStateChanged(b64)
            }
            delegates[key] = del
            panel.delegate = del
        }
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        openPanels[key] = panel
    }
}
