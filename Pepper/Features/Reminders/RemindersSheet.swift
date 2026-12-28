import SwiftUI

/// When the phone announces the payments.
struct RemindersSheet: View {
  let data: Dashboard?
  @State private var reminders = PaymentReminders.shared
  @State private var asking = false
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var phase

  var body: some View {
    PepperSheet(title: "Avisos de pago") {
      VStack(alignment: .leading, spacing: 18) {
        VStack(spacing: 0) {
          Toggle("Avisarme el día de pago", isOn: on).frame(minHeight: 52).disabled(asking)
            .accessibilityIdentifier("remindersOn")
          if reminders.settings.on {
            BudgetLine()
            DatePicker("Hora", selection: time, displayedComponents: .hourAndMinute).frame(minHeight: 52)
            BudgetLine()
            Toggle("También un día antes", isOn: bind(\.dayBefore)).frame(minHeight: 52)
              .accessibilityIdentifier("remindersBefore")
            BudgetLine()
            Toggle("Mostrar montos", isOn: bind(\.amounts)).frame(minHeight: 52)
              .accessibilityIdentifier("remindersAmounts")
          }
        }.tint(.pepperGreen).pepperCard()
        if reminders.blocked {
          VStack(alignment: .leading, spacing: 8) {
            Text("Las notificaciones de Popps están apagadas en tu iPhone.")
            Button("Abrir Ajustes") {
              if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }.foregroundStyle(Color.pepper).frame(minHeight: 44)
          }.pepperCard(.pepperSand)
        } else if reminders.settings.on {
          next
        }
        footnote(
          "Un solo aviso por día, aunque tengas varios pagos. Se actualizan cada vez que abres Popps.")
        let cards = Set(data?.undatedCards.map(\.titled) ?? []).sorted()
        if !cards.isEmpty {
          footnote("Sin fecha de pago no hay aviso: " + ReminderPlan.list(cards) + ".")
        }
      }
    }
    .foregroundStyle(Color.ink)
    .task { await reminders.refresh() }
    .onChange(of: phase) { _, new in if new == .active { Task { await reminders.refresh() } } }
  }

  @ViewBuilder private var next: some View {
    if let first = reminders.scheduled.first {
      CardSection(title: "Próximo aviso") {
        VStack(alignment: .leading, spacing: 3) {
          Text(LocalDay.text(first.shows, format: "EEEE d 'de' MMMM") + ", " + clock)
          Text(first.title + ". " + first.body).font(.footnote).foregroundStyle(Color.welcomeCaption)
        }.accessibilityElement(children: .combine).accessibilityIdentifier("remindersNext")
      }
    } else if data?.budget?.due == nil {
      Text("No pudimos cargar tus pagos. Los avisos se programan cuando carguen.").pepperCard()
    } else {
      Text("No tienes pagos pendientes con fecha.").pepperCard()
    }
  }

  private var clock: String { time.wrappedValue.formatted(date: .omitted, time: .shortened) }

  private var on: Binding<Bool> {
    Binding(get: { reminders.settings.on }, set: { value in
      asking = true
      Task {
        await reminders.update { $0.on = value }
        asking = false
      }
    })
  }

  private var time: Binding<Date> {
    let start = Calendar.current.startOfDay(for: .now)
    return Binding(
      get: {
        let minutes = reminders.settings.minutes
        return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: start) ?? start
      },
      set: { value in
        let parts = Calendar.current.dateComponents([.hour, .minute], from: value)
        Task { await reminders.update { $0.minutes = (parts.hour ?? 9) * 60 + (parts.minute ?? 0) } }
      })
  }

  private func bind(_ key: WritableKeyPath<ReminderSettings, Bool> & Sendable) -> Binding<Bool> {
    Binding(
      get: { reminders.settings[keyPath: key] },
      set: { value in Task { await reminders.update { $0[keyPath: key] = value } } })
  }

  private func footnote(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.horizontal, 16)
      .fixedSize(horizontal: false, vertical: true)
  }
}
