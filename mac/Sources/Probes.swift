import Foundation
import DiskArbitration
import IOKit.ps
import IOKit.pwr_mgt
import Darwin

/// Small questions put to macOS about drives and the battery.
enum Probe {
    /// How a drive is connected: "USB", "Secure Digital", "Virtual Interface" (a .dmg file)...
    static func connection(_ url: URL) -> String {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
              let info = DADiskCopyDescription(disk) as? [String: Any] else { return "" }
        return info[kDADiskDescriptionDeviceProtocolKey as String] as? String ?? ""
    }

    /// True when this app is keeping the screen awake, which is what video players do while playing.
    /// It says nothing about which video.
    static func isPlayingVideo(_ app: String) -> Bool {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess,
              let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        for (pid, list) in all {
            let awake = list.contains {
                let type = $0["AssertType"] as? String ?? ""
                return type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion"
            }
            guard awake else { continue }
            var path = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(pid.int32Value, &path, UInt32(path.count)) > 0,
               Core.appName(String(cString: path)) == app { return true }
        }
        return false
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
