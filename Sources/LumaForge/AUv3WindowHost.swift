import AppKit
import AVFoundation
import CoreAudioKit
import Foundation

@MainActor
public final class AUv3WindowHost {
    private var openPanels: [String: NSPanel] = [:]
    private var retainedUnits: [String: AVAudioUnit] = [:]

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
                panel.center()
                panel.makeKeyAndOrderFront(nil)
                openPanels[key] = panel
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }
}
