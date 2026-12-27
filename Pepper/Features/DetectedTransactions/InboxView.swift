import SwiftUI

struct InboxView: View {
  private enum Sheet: Identifiable {
    case review(BankAlert, NoticeLink.Ref? = nil), edit(BankAlert)
    var id: String {
      switch self {
      case .review(let alert, _): "review-" + alert.code
      case .edit(let alert): "edit-" + alert.code
      }
    }
  }

  let dashboard: DashboardModel
  @State private var model: InboxModel
  @State private var filter = "pending"
  @State private var sheet: Sheet?
  @State private var discarding: BankAlert?
  /// Nil while it is unknown: then nothing is offered.
  @State private var mail: MailForwarding?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(dashboard: DashboardModel) {
    self.dashboard = dashboard
    _model = State(initialValue: InboxModel(api: dashboard.repository))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Picker("Estado", selection: $filter) {
          Text("Pendientes").tag("pending")
          Text("Aceptados").tag("accepted")
          Text("Descartados").tag("discarded")
        }.pickerStyle(.segmented)
        if filter == "pending" {
          Text("Solo los movimientos que confirmes cambiarán tu saldo.")
            .font(.footnote).foregroundStyle(Color.welcomeCaption)
        }
        if let notice = model.notice {
          Label(notice, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.pepper)
            .accessibilityIdentifier("inboxNotice")
        }
        if sheet == nil, let error = model.error {
          Text(error).font(.subheadline).foregroundStyle(Color.pepperError)
        }
        content
      }
      .padding(.horizontal, 20).padding(.vertical, 12)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle("Bandeja").navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        NavigationLink {
          MailForwardingView(api: dashboard.repository)
        } label: {
          Image(systemName: mail?.working == false ? "envelope.badge" : "envelope")
        }.accessibilityLabel("Avisos por correo")
      }
    }
    .task(id: filter) { await model.show(filter) }
    // It also runs when coming back from setting it up.
    .task { await checkMail() }
    .refreshable {
      async let list: Void = model.load()
      async let status: Void = checkMail()
      _ = await (list, status)
    }
    .onChange(of: filter) { model.clearMessages() }
    .hidePotts(sheet != nil || discarding != nil)
    .sheet(item: $sheet) { item in
      switch item {
      case .review(let alert, let link):
        AlertReviewSheet(
          alert: alert, model: model, dashboard: dashboard, link: link, finished: finish)
      case .edit(let alert):
        AlertEditSheet(
          alert: alert, bank: bank(alert), model: model, data: dashboard.data,
          repository: dashboard.repository,
          completed: { link in await proceed(alert.code, link) }, finished: { finish() })
      }
    }
    .confirmationDialog(
      "¿Descartar este aviso?", isPresented: discardShown, titleVisibility: .visible,
      presenting: discarding
    ) { alert in
      Button("Descartar aviso", role: .destructive) { Task { await discard(alert) } }
      Button("Cancelar", role: .cancel) {}
    } message: { _ in
      Text("Quedará en Descartados. Tu saldo no cambia.")
    }
  }

  @ViewBuilder private var content: some View {
    if model.failed {
      Text("No pudimos consultar la bandeja.")
      Button("Reintentar") { Task { await model.load() } }.frame(minHeight: 44)
    } else if let items = model.items {
      if items.isEmpty {
        if filter == "pending" {
          PoppsFace(size: 84).frame(maxWidth: .infinity).padding(.top, 24)
        }
        Text(filter == "pending" ? "Todo revisado. No tienes avisos pendientes."
          : "Sin avisos en esta sección.")
          .foregroundStyle(Color.welcomeCaption).multilineTextAlignment(.center)
          .frame(maxWidth: .infinity).padding(.vertical, 20)
        if filter == "pending", let mail, mail.available {
          if mail.working {
            // The date may end in "p. m.", so nothing follows it.
            Text("Tus avisos llegan solos por correo."
              + (mail.receivedText.map { "\nÚltimo: " + $0 } ?? ""))
              .font(.footnote).foregroundStyle(Color.welcomeCaption).multilineTextAlignment(.center)
              .frame(maxWidth: .infinity).accessibilityIdentifier("mailWorking")
          } else {
            NavigationLink(mail.address == nil ? "Recibir avisos por correo" : "Terminar de configurar los avisos") {
              MailForwardingView(api: dashboard.repository)
            }.font(.headline).foregroundStyle(Color.pepper).frame(maxWidth: .infinity, minHeight: 44)
          }
        }
      }
      ForEach(items) { alert in
        AlertCard(
          alert: alert, bank: bank(alert), busy: model.saving,
          review: { open(.review(alert)) }, edit: { open(.edit(alert)) },
          discard: { discarding = alert })
      }
      if model.hasMore {
        Button(model.loadingMore ? "Cargando…" : "Ver más") { Task { await model.loadMore() } }
          .disabled(model.loadingMore).frame(maxWidth: .infinity, minHeight: 44)
      }
    } else {
      ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
    }
  }

  private func checkMail() async {
    if let next = try? await dashboard.repository.forwarding() { mail = next }
  }
  private var discardShown: Binding<Bool> {
    Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } })
  }
  private func bank(_ alert: BankAlert) -> String {
    dashboard.data?.banks.first { $0.code == alert.bank }?.name ?? alert.bank
  }
  private func open(_ next: Sheet) {
    model.clearMessages()
    sheet = next
  }
  private func discard(_ alert: BankAlert) async {
    let outcome = await model.resolve(.discard(alert), success: "Aviso descartado.")
    if outcome != .failed { await refresh() }
  }
  /// The notice is complete, so its review comes next. The balance has not changed yet.
  private func proceed(_ code: String, _ link: NoticeLink.Ref?) async {
    await model.load()
    guard let alert = model.items?.first(where: { $0.code == code }), alert.blocker() == nil
    else { return finish() }
    open(.review(alert, link))
  }
  /// The notice was resolved or is out of date, so its sheet no longer applies.
  private func finish(_ next: Dashboard? = nil) {
    sheet = nil
    Task {
      // The list changes once it can be seen.
      try? await Task.sleep(for: .milliseconds(350))
      withAnimation(reduceMotion ? nil : .snappy) {
        model.release()
        if let next { dashboard.show(next) }
      }
      if next == nil { await refresh() } else { await model.load() }
    }
  }
  private func refresh() async {
    async let list: Void = model.load()
    async let balances: Void = dashboard.reload()
    _ = await (list, balances)
  }
}

private struct AlertCard: View {
  let alert: BankAlert
  let bank: String
  let busy: Bool
  let review, edit, discard: () -> Void
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let blocker = alert.isPending ? alert.blocker() : nil
    VStack(alignment: .leading, spacing: 10) {
      let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
        : AnyLayout(HStackLayout(alignment: .top))
      layout {
        VStack(alignment: .leading, spacing: 3) {
          Text(alert.title)
          Text([place, alert.accountText ?? bank, alert.dateText].compactMap { $0 }
            .joined(separator: " · "))
            .font(.footnote).foregroundStyle(Color.welcomeCaption)
        }
        Spacer(minLength: 4)
        if let amount = alert.amountText {
          Text(amount).monospacedDigit()
            .foregroundStyle(alert.isIncome ? Color.pepper : Color.ink)
        }
      }
      if let blocker { warning(blocker) }
      if alert.isPending, alert.hasMatches { warning("Posible duplicado") }
      if alert.isPending {
        HStack {
          primary(blocked: blocker != nil)
            .font(.subheadline.bold()).foregroundStyle(.white).buttonStyle(.borderedProminent)
            .tint(Color.pepperGreen)
          Spacer()
          if !alert.isUnsupported {
            PepperActionsMenu(label: "Más opciones de " + alert.title, row: true) {
              Button(action: edit) { Label("Editar", systemImage: "pencil") }
              Button(role: .destructive, action: discard) {
                Label("Descartar", systemImage: "trash")
              }
            }
          }
        }.disabled(busy)
      }
    }
    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.pepperSoft, in: RoundedRectangle(cornerRadius: 22))
    .accessibilityElement(children: .contain).accessibilityIdentifier("alert-" + alert.code)
  }

  /// The title is the concept, when there is one.
  private var place: String? {
    alert.draft.concept == nil || alert.draft.description == nil ? nil : alert.party.name
  }

  @ViewBuilder private func primary(blocked: Bool) -> some View {
    if alert.isUnsupported {
      Button("Descartar", action: discard)
    } else if blocked {
      Button("Completar datos", action: edit)
    } else {
      Button(alert.hasMatches ? "Comparar" : "Revisar", action: review)
    }
  }

  private func warning(_ text: String) -> some View {
    Label(text, systemImage: "exclamationmark.triangle").font(.footnote.weight(.medium))
      .padding(.horizontal, 10).padding(.vertical, 6)
      .background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 12))
  }
}
