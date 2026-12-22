import CoreGraphics
import Foundation

/// Brightness of the built-in display, 0 to 100. macOS has no public API for it, so this uses the
/// system's own DisplayServices framework (Intel and Apple silicon). It is loaded at run time: if a
/// macOS version drops it, only this entity is missing. External displays are left alone.
/// All methods run on the queue passed to `observe`.
final class DisplayBrightness: @unchecked Sendable {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Register = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?, CFNotificationCallback) -> Int32

    static let shared = DisplayBrightness()

    private let canChange: CanChange?
    private let get: Get?
    private let set: Set?
    private let register: Register?

    private var queue: DispatchQueue?
    private var onChange: (@Sendable () -> Void)?
    private var observed: CGDirectDisplayID?
    private var reportPending = false
    private var seen = false
    private var lastWhileOn: Int?
    private var restoreLogged = false

    private init() {
        let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        func function<T>(_ name: String, _ type: T.Type) -> T? {
            framework.flatMap { dlsym($0, "DisplayServices" + name) }.map { unsafeBitCast($0, to: type) }
        }
        canChange = function("CanChangeBrightness", CanChange.self)
        get = function("GetBrightness", Get.self)
        set = function("SetBrightness", Set.self)
        register = function("RegisterForBrightnessChangeNotifications", Register.self)
    }

    /// nil on a Mac without a built-in display and while a MacBook's lid is closed.
    private var display: CGDirectDisplayID? {
        guard let canChange, get != nil, set != nil else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 && canChange($0) }
    }

    /// Whether this Mac has the entity. Once seen it stays, so that a closed lid does not remove it from
    /// Home Assistant. For the same reason every MacBook counts (`isLaptop`), even if it starts with a closed lid.
    func isSupported(isLaptop: Bool) -> Bool {
        if display != nil { seen = true }
        return seen || (isLaptop && set != nil)
    }

    /// nil while the display is off; the last value then stays valid.
    func current() -> Int? {
        var value: Float = 0
        guard let display, CGDisplayIsAsleep(display) == 0, let get, get(display, &value) == 0 else { return nil }
        let percent = Int((min(max(value, 0), 1) * 100).rounded())
        lastWhileOn = percent
        return percent
    }

    /// The brightness from before the display went off; nil while it is on or if none is known.
    func valueToRestore() -> Int? {
        let previous = lastWhileOn
        return current() == nil ? previous : nil
    }

    /// After waking the display macOS may settle on a darker value than before. Looks again a few times
    /// and raises it back, never lowers it. Logs one line, and only if it had to step in.
    func restore(_ percent: Int) {
        restoreLogged = false
        for delay in [0.0, 3, 8] {
            queue?.asyncAfter(deadline: .now() + delay) { [self] in
                guard let now = current(), now < percent - 2 else { return }
                do {
                    try change(to: percent)
                    if !restoreLogged { logMessage("Brightness after display wake was \(now) %, restored to \(percent) %") }
                } catch {
                    if !restoreLogged { logMessage("Brightness could not be restored: \(error)", .warning) }
                }
                restoreLogged = true
            }
        }
    }

    func change(to percent: Int) throws {
        guard let display, let set else { throw ShellError.failed("no built-in display with adjustable brightness") }
        let status = set(display, Float(percent) / 100)
        guard status == 0 else { throw ShellError.failed("macOS refused the brightness (\(status))") }
    }

    func observe(on queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
        self.queue = queue
        self.onChange = onChange
        follow()
    }

    /// A MacBook's display appears only when the lid opens; called again whenever the status is published.
    func follow() {
        guard onChange != nil, let register, let display, display != observed else { return }
        observed = display
        // macOS calls back on the main run loop, so it has to be registered there.
        DispatchQueue.main.async {
            let status = register(display, nil) { _, _, _, _, _ in DisplayBrightness.shared.changed() }
            if status != 0 { logMessage("Brightness changes could not be observed (\(status))", .warning) }
        }
    }

    /// Automatic brightness and the brightness keys change the value in many small steps.
    /// One message with the final value is enough.
    private func changed() {
        queue?.async { [self] in
            guard !reportPending else { return }
            reportPending = true
            queue?.asyncAfter(deadline: .now() + 1) { [self] in
                reportPending = false
                onChange?()
            }
        }
    }
}
