import SwiftUI

/// The bell of home, with a gold dot while there is something new.
struct NotificationBell: View {
  let count: Int
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HeaderIcon("bell", quiet: true)
        .overlay(alignment: .topTrailing) {
          if count > 0 {
            Circle().fill(Color.pepperGold).frame(width: 12, height: 12)
              .overlay(Circle().strokeBorder(Color.pepperHomeSurface, lineWidth: 2).padding(-2))
              .offset(x: -3, y: 3)
              .transition(.scale.combined(with: .opacity))
          }
        }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      count == 0 ? "Notificaciones" : "Notificaciones, \(count) \(count == 1 ? "nueva" : "nuevas")")
    .accessibilityIdentifier("homeBell")
  }
}

struct NotificationsScreen: View {
  let model: DashboardModel
  /// Those that were new when the screen opened stay marked while it is open.
  @State private var fresh = Set<String>()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let list = model.data?.notifications {
          if list.items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
              Text("No tienes notificaciones.")
              Text("Aquí verás los pagos que lleguen a su fecha y los cambios que haga ChatGPT.")
                .font(.footnote).foregroundStyle(Color.welcomeCaption)
            }.pepperCard()
          }
          if !list.payments.isEmpty {
            CardSection(title: "Por pagar") {
              ForEach(list.payments) { item in
                if item.id != list.payments.first?.id { BudgetLine() }
                NavigationLink { DueScreen(model: model) } label: {
                  NotificationRow(item: item, fresh: fresh.contains(item.id), arrow: "chevron.right")
                }.buttonStyle(.plain)
              }
            }
          }
          if !list.activity.isEmpty {
            CardSection(title: "Actividad") {
              ForEach(list.activity) { item in
                if item.id != list.activity.first?.id { BudgetLine() }
                ActivityRow(item: item, fresh: fresh.contains(item.id))
              }
            }
          }
        } else if model.data != nil {
          VStack(alignment: .leading, spacing: 8) {
            Text("No pudimos cargar tus notificaciones.")
            Button("Reintentar") { Task { await model.reload() } }.frame(minHeight: 44)
          }.pepperCard()
        }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle("Notificaciones")
    .refreshable { await model.reload() }
    .task(id: model.newNotifications) {
      // Also what arrives while it is open.
      let new = model.data?.notifications?.new(after: model.notificationsSeen) ?? []
      guard !new.isEmpty else { return }
      fresh.formUnion(new.map(\.id))
      await model.seeNotifications()
    }
  }
}

/// A change can be long, so it opens in place.
private struct ActivityRow: View {
  let item: Notifications.Item
  let fresh: Bool
  @State private var open = false

  /// The text of a change has one fact per line.
  private var long: Bool { item.body.split(separator: "\n").count > 2 }

  var body: some View {
    if long {
      Button { withAnimation(.snappy) { open.toggle() } } label: {
        NotificationRow(item: item, fresh: fresh, arrow: open ? "chevron.up" : "chevron.down", lines: open ? nil : 2)
      }
      .buttonStyle(.plain)
      .accessibilityHint(open ? "Muestra menos" : "Muestra todo el cambio")
    } else {
      NotificationRow(item: item, fresh: fresh, lines: nil)
    }
  }
}

private struct NotificationRow: View {
  let item: Notifications.Item
  let fresh: Bool
  var arrow: String?
  var lines: Int? = 2

  private var symbol: String {
    switch item.kind {
    case "payment": "calendar"
    case "connection": "link"
    default: "square.and.pencil"
    }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 11) {
      Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Color.pepper)
        .frame(width: 38, height: 38)
        .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(item.title)
        Text(item.body).font(.footnote).foregroundStyle(Color.welcomeCaption).lineLimit(lines)
        if !item.isPayment {
          Text(LocalDay.near(item.at) + ", " + LocalDay.text(item.at, format: "h:mm a"))
            .font(.footnote).foregroundStyle(Color.welcomeCaption)
        }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 4)
      if fresh {
        Circle().fill(Color.pepperGold).frame(width: 9, height: 9).padding(.top, 7)
          .accessibilityLabel("Nueva")
      }
      if let arrow {
        Image(systemName: arrow).font(.footnote).foregroundStyle(Color.welcomeCaption)
          .padding(.top, 4).accessibilityHidden(true)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("notification-" + item.id)
  }
}
