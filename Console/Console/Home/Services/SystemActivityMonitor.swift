import AppKit
import Observation

/// Tracks system and display sleep so automated refreshes stay quiet until
/// the user is back. Dark wakes (Power Nap) leave the displays asleep, so
/// they remain paused.
@MainActor
@Observable
final class SystemActivityMonitor {
    static let shared = SystemActivityMonitor()

    /// Time for the network to return after wake before a catch-up refresh.
    nonisolated static let resumeGrace: TimeInterval = 10

    private(set) var isPaused: Bool

    @ObservationIgnored private var systemAsleep = false
    @ObservationIgnored private var screensAsleep: Bool
    @ObservationIgnored private let displayIsAsleep: @MainActor () -> Bool
    @ObservationIgnored private var handlers: [@MainActor (Bool) -> Void] = []
    @ObservationIgnored private let center: NotificationCenter
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(
        center: NotificationCenter = NSWorkspace.shared.notificationCenter,
        displayIsAsleep: @escaping @MainActor () -> Bool = { CGDisplayIsAsleep(CGMainDisplayID()) != 0 }
    ) {
        self.center = center
        self.displayIsAsleep = displayIsAsleep
        let asleep = displayIsAsleep()
        screensAsleep = asleep
        isPaused = asleep
        observe(NSWorkspace.willSleepNotification) { $0.systemAsleep = true }
        observe(NSWorkspace.didWakeNotification) {
            $0.systemAsleep = false
            $0.screensAsleep = $0.displayIsAsleep()
        }
        observe(NSWorkspace.screensDidSleepNotification) { $0.screensAsleep = true }
        observe(NSWorkspace.screensDidWakeNotification) { $0.screensAsleep = false }
    }

    isolated deinit {
        observers.forEach(center.removeObserver)
    }

    /// Called with the new paused value, only when it changes.
    func onChange(_ handler: @escaping @MainActor (Bool) -> Void) {
        handlers.append(handler)
    }

    private func observe(_ name: Notification.Name, _ change: @escaping @MainActor (SystemActivityMonitor) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                let paused = self.systemAsleep || self.screensAsleep
                guard paused != self.isPaused else { return }
                self.isPaused = paused
                self.handlers.forEach { $0(paused) }
            }
        })
    }
}
