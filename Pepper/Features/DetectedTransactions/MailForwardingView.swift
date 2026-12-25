import SwiftUI

/// Guides the owner through the forwarding, which Gmail only allows to set up on a computer.
struct MailForwardingView: View {
  @State private var model: MailForwardingModel
  @State private var closing = false
  @State private var showSteps = false
  @State private var copied: String?
  /// Gmail does not say when the owner confirms, so the app only knows that the link was opened.
  @AppStorage("pepper.mail.openedLink") private var openedLink = ""
  @Environment(\.openURL) private var openURL

  init(api: any MailForwardingAPI) {
    _model = State(initialValue: MailForwardingModel(api: api))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        if let error = model.error {
          Text(error).font(.subheadline).foregroundStyle(Color.pepperError)
        }
        content
      }
      .padding(.horizontal, 20).padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle("Avisos por correo").navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if model.status?.address != nil {
        ToolbarItem(placement: .topBarTrailing) {
          PepperActionsMenu {
            Button(role: .destructive) { closing = true } label: {
              Label("Desactivar dirección", systemImage: "xmark.circle")
            }
          }.disabled(model.saving)
        }
      }
    }
    .task { await model.follow() }
    .refreshable { await model.load() }
    .sensoryFeedback(.success, trigger: copied) { _, new in new != nil }
    .hidePotts(true)
    .confirmationDialog(
      "¿Desactivar tu dirección?", isPresented: $closing, titleVisibility: .visible
    ) {
      Button("Desactivar", role: .destructive) { Task { await model.close() } }
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text("Dejarás de recibir avisos. Si la activas otra vez, será una dirección distinta y tendrás que cambiarla en Gmail.")
    }
  }

  @ViewBuilder private var content: some View {
    if let status = model.status {
      if !status.available {
        Text("Recibir avisos por correo todavía no está disponible.")
          .foregroundStyle(Color.welcomeCaption)
      } else if let address = status.address {
        active(status, address)
      } else {
        intro
      }
    } else if model.failed {
      Text("No pudimos consultar tu dirección.")
      Button("Reintentar") { Task { await model.load() } }.frame(minHeight: 44)
    } else {
      ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
    }
  }

  @ViewBuilder private var intro: some View {
    Text("Recibe los avisos de tu banco en la bandeja").font(.title2.bold())
    Text("Popps te da una dirección privada. En Gmail creas un filtro que reenvía ahí solo los avisos de APAP, Banreservas, BHD y Popular.")
    fact("Tú confirmas cada movimiento antes de que cambie tu saldo.", "checkmark.circle")
    fact("Popps no entra a tu correo ni guarda el texto de los avisos.", "lock")
    fact("Se configura una sola vez y necesitas una computadora.", "desktopcomputer")
    Button(model.saving ? "Creando…" : "Crear mi dirección") { Task { await model.open() } }
      .buttonStyle(PepperPrimaryButton()).disabled(model.saving).padding(.top, 6)
  }

  @ViewBuilder private func active(_ status: MailForwarding, _ address: String) -> some View {
    if let received = status.receivedText {
      Label("Funciona. Último aviso: " + received, systemImage: "checkmark.circle.fill")
        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.pepper)
    } else {
      Text("Sigue estos pasos en Gmail, desde una computadora.")
        .font(.subheadline).foregroundStyle(Color.welcomeCaption)
    }
    if let rejected = status.rejectedText {
      Label(
        "El " + rejected + " llegó un correo que no pudimos verificar como del banco. No lo agregamos.",
        systemImage: "exclamationmark.triangle"
      )
      .font(.footnote.weight(.medium)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 14))
    }
    if status.last_received_at == nil || showSteps {
      steps(status, address)
    } else {
      card("Tu dirección") { value(address, "dirección") }
      Button("Ver los pasos otra vez") { showSteps = true }.frame(minHeight: 44)
        .foregroundStyle(Color.pepper)
    }
  }

  @ViewBuilder private func steps(_ status: MailForwarding, _ address: String) -> some View {
    card("1. Agrega tu dirección") {
      Text("En Gmail abre Configuración → Ver toda la configuración → Reenvío y correo POP/IMAP → Agregar una dirección de reenvío, y pega esta:")
      value(address, "dirección")
    }
    card("2. Confirma el reenvío") {
      if let link = status.confirmation {
        if openedLink == status.confirmationID {
          Label("Enlace abierto", systemImage: "checkmark.circle.fill")
            .fontWeight(.semibold).foregroundStyle(Color.pepper)
          Text("Si confirmaste en Gmail, recárgalo en la computadora y sigue con el filtro.")
          Button("Abrir el enlace otra vez") { openURL(link) }
            .foregroundStyle(Color.pepper).frame(minHeight: 44)
        } else {
          Text("Gmail envió el enlace de confirmación. Ábrelo y confirma. Después recarga Gmail en la computadora.")
          Button("Confirmar en Gmail") {
            openURL(link) { if $0 { openedLink = status.confirmationID ?? "" } }
          }.buttonStyle(PepperPrimaryButton())
        }
      } else if status.last_received_at != nil {
        Text("Si Gmail pide confirmar otra vez, el enlace aparecerá aquí.")
      } else {
        HStack(spacing: 10) {
          ProgressView()
          Text("Esperando el enlace de Gmail. Aparecerá aquí solo.")
        }
      }
      Text("Deja inhabilitado el reenvío de todo el correo. El filtro enviará solo los avisos.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
    }
    card("3. Crea el filtro") {
      Text("Pega esto en el buscador de Gmail, abre las opciones de búsqueda y elige Crear filtro:")
      value(status.gmail_filter, "filtro")
      Text("Marca Reenviar a, elige tu dirección y guarda el filtro.")
    }
    card("4. Espera el próximo aviso") {
      Text("El filtro solo funciona con los correos nuevos. Cuando llegue el primero, lo verás en tu bandeja.")
    }
  }

  private func card(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      content()
    }
    .font(.subheadline).padding(16).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.pepperSoft, in: RoundedRectangle(cornerRadius: 22))
  }

  /// Sharing takes the text to the computer when the clipboard is not shared with it.
  private func value(_ text: String, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(text).font(.callout.monospaced().weight(.semibold)).textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 22) {
        Button {
          UIPasteboard.general.string = text
          copied = name
        } label: {
          Label(copied == name ? "Copiado" : "Copiar",
            systemImage: copied == name ? "checkmark" : "doc.on.doc")
            .frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel(copied == name ? "Copiado" : "Copiar " + name)
        ShareLink(item: text) {
          Label("Enviar", systemImage: "square.and.arrow.up")
            .frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel("Enviar " + name)
      }.font(.subheadline.bold()).foregroundStyle(Color.pepper)
    }
    .padding(.horizontal, 14).padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.pepperCardPaper, in: RoundedRectangle(cornerRadius: 14))
  }

  private func fact(_ text: String, _ icon: String) -> some View {
    Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(Color.pepper) }
      .font(.subheadline)
  }
}
