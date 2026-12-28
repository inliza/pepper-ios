import Foundation
import UserNotifications

/// Keeps the notices of the phone equal to what is still to be paid.
///
/// The phone shows them by itself, without a server, from what the app read the last time it was open.
@MainActor @Observable
final class PaymentReminders {
  static let shared = PaymentReminders(defaults: preferences)

  /// The example data starts without notices every time.
  private static var preferences: UserDefaults {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let name = "pepper.reminders.example"
        UserDefaults.standard.removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name) ?? .standard
      }
    #endif
    return .standard
  }

  private(set) var settings: ReminderSettings
  /// The phone does not let Popps show notices.
  private(set) var blocked = false
  /// A notice was tapped and its payments are not on screen yet.
  var opening = false
  private(set) var scheduled = [Reminder]()

  private let defaults: UserDefaults
  private var lines: [ReminderPlan.Line]?
  private var work: Task<Void, Never>?
  private let taps = ReminderTaps()

  private enum Key {
    static let on = "pepper.reminders.on", minutes = "pepper.reminders.minutes"
    static let before = "pepper.reminders.before", amounts = "pepper.reminders.amounts"
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let usual = ReminderSettings()
    settings = ReminderSettings(
      on: defaults.bool(forKey: Key.on),
      minutes: defaults.object(forKey: Key.minutes) == nil
        ? usual.minutes : min(1439, max(0, defaults.integer(forKey: Key.minutes))),
      dayBefore: defaults.bool(forKey: Key.before),
      amounts: defaults.object(forKey: Key.amounts) == nil ? usual.amounts : defaults.bool(forKey: Key.amounts))
  }

  /// Before the app finishes launching, or the tap that opened it is lost.
  func listen() { UNUserNotificationCenter.current().delegate = taps }

  /// Turning them on asks for permission the first time.
  func update(_ change: (inout ReminderSettings) -> Void) async {
    var next = settings
    change(&next)
    if next.on, !settings.on {
      let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
        ?? false
      blocked = !allowed
      guard allowed else { return }
    }
    settings = next
    defaults.set(next.on, forKey: Key.on)
    defaults.set(next.minutes, forKey: Key.minutes)
    defaults.set(next.dayBefore, forKey: Key.before)
    defaults.set(next.amounts, forKey: Key.amounts)
    schedule()
  }

  /// The permission can change in the settings of the phone while the app is closed.
  func refresh() async {
    let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    blocked = status == .denied
    if !blocked { schedule() }
  }

  func sync(_ lines: [ReminderPlan.Line]) {
    self.lines = lines
    schedule()
  }

  /// The payments of a closed session are not announced to whoever has the phone.
  func forget() {
    lines = nil
    opening = false
    work?.cancel()
    scheduled = []
    work = Task { await Self.replace(with: [], minutes: 0, days: []) }
  }

  private func schedule() {
    guard let lines else { return }
    let next = ReminderPlan.reminders(lines, settings: settings)
    scheduled = next
    let days = Set(lines.map(\.day)), minutes = settings.minutes
    work?.cancel()
    work = Task { await Self.replace(with: next, minutes: minutes, days: days) }
  }

  private static func replace(with next: [Reminder], minutes: Int, days: Set<String>) async {
    let center = UNUserNotificationCenter.current()
    let old = await center.pendingNotificationRequests().map(\.identifier)
    let shown = await center.deliveredNotifications().map(\.request.identifier)
    guard !Task.isCancelled else { return }
    let kept = Set(next.map(\.id))
    center.removePendingNotificationRequests(
      withIdentifiers: old.filter { $0.hasPrefix(Reminder.prefix) && !kept.contains($0) })
    // A notice already shown goes away once everything of its day is paid.
    center.removeDeliveredNotifications(
      withIdentifiers: shown.filter { id in
        id.hasPrefix(Reminder.prefix) && !days.contains { id.hasPrefix(Reminder.prefix + $0) }
      })
    for reminder in next {
      guard let moment = ReminderPlan.moment(reminder.shows, minutes: minutes) else { continue }
      let content = UNMutableNotificationContent()
      content.title = reminder.title
      content.body = reminder.body
      content.sound = .default
      content.threadIdentifier = Reminder.prefix
      // The same id replaces the previous notice of that day.
      center.add(
        UNNotificationRequest(
          identifier: reminder.id, content: content,
          trigger: UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)),
        withCompletionHandler: nil)
    }
  }
}

private final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate {
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) { completionHandler([.banner, .list, .sound]) }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let ours = response.notification.request.identifier.hasPrefix(Reminder.prefix)
      && response.actionIdentifier == UNNotificationDefaultActionIdentifier
    if ours { Task { @MainActor in PaymentReminders.shared.opening = true } }
    completionHandler()
  }
}
