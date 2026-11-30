import Foundation
import IOKit
import IOKit.hid
import IOKit.pwr_mgt

/// Reads the MacBook lid hinge angle from its HID sensor (Apple 0x8104, usage page 0x20,
/// usage 0x8A). 2019 16" MacBook Pro and newer have it; some M1/M2 models do not.
final class LidAngleSensor {
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?

    init() {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDProductIDKey: 0x8104,
            kIOHIDPrimaryUsagePageKey: 0x0020,
            kIOHIDPrimaryUsageKey: 0x008A,
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)
        IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = mgr
        guard let set = IOHIDManagerCopyDevices(mgr) else { return }
        let count = CFSetGetCount(set)
        var values = [UnsafeRawPointer?](repeating: nil, count: count)
        CFSetGetValues(set, &values)
        for v in values {
            guard let v else { continue }
            let d = Unmanaged<IOHIDDevice>.fromOpaque(v).takeUnretainedValue()
            if IOHIDDeviceOpen(d, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
                device = d
                break
            }
        }
    }

    var isAvailable: Bool { device != nil && angle() != nil }

    /// Degrees: about 0 when shut, about 130 when fully open.
    func angle() -> Double? {
        guard let device else { return nil }
        var report = [UInt8](repeating: 0, count: 8)
        var length = CFIndex(report.count)
        let r = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &report, &length)
        guard r == kIOReturnSuccess, length >= 3 else { return nil }
        return Double(UInt16(report[2]) << 8 | UInt16(report[1]))
    }
}

/// True when the lid is shut, from the power manager. Works on every MacBook.
func clamshellClosed() -> Bool {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return false }
    defer { IOObjectRelease(root) }
    let v = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
    return (v?.takeRetainedValue() as? Bool) ?? false
}

/// Hears about system sleep and wake. When the Mac is about to sleep it may wait up to
/// 30 seconds for us to acknowledge, which is the window a hand-over has to finish in
/// if the lid sensor did not start it earlier.
final class SleepWatcher {
    // IOKit message constants are C macros Swift cannot import.
    private static let canSystemSleep: UInt32 = 0xE000_0270
    private static let systemWillSleep: UInt32 = 0xE000_0280
    private static let systemHasPoweredOn: UInt32 = 0xE000_0300

    /// Called before sleep. Call `allow` when ready (or the deadline will).
    var willSleep: ((_ allow: @escaping () -> Void) -> Void)?
    var didWake: (() -> Void)?

    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0

    func start() {
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(refcon, &notifyPort, { refcon, _, messageType, argument in
            guard let refcon else { return }
            let me = Unmanaged<SleepWatcher>.fromOpaque(refcon).takeUnretainedValue()
            me.handle(messageType, argument)
        }, &notifier)
        if let notifyPort {
            CFRunLoopAddSource(CFRunLoopGetMain(),
                               IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(),
                               .commonModes)
        }
    }

    private func handle(_ type: UInt32, _ argument: UnsafeMutableRawPointer?) {
        let token = Int(bitPattern: argument)
        switch type {
        case Self.canSystemSleep:
            IOAllowPowerChange(rootPort, token)
        case Self.systemWillSleep:
            var done = false
            let allow = { [weak self] in
                guard let self, !done else { return }
                done = true
                IOAllowPowerChange(self.rootPort, token)
            }
            // macOS gives up waiting after 30 s; leave a margin.
            DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: allow)
            if let willSleep { willSleep(allow) } else { allow() }
        case Self.systemHasPoweredOn:
            didWake?()
        default:
            break
        }
    }
}
