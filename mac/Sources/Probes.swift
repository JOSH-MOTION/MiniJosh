import Foundation
import DiskArbitration
import IOKit.ps

/// Small questions put to macOS about drives and the battery.
enum Probe {
    /// How a drive is connected: "USB", "Secure Digital", "Virtual Interface" (a .dmg file)...
    static func connection(_ url: URL) -> String {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
              let info = DADiskCopyDescription(disk) as? [String: Any] else { return "" }
        return info[kDADiskDescriptionDeviceProtocolKey as String] as? String ?? ""
    }

    static func power() -> Power? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int,
                  let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return Power(percent: now * 100 / full,
                         plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }
}
