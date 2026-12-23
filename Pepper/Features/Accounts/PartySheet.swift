import Observation
import SwiftUI

/// A person or business whose money the user keeps.
struct Party: Decodable, Identifiable, Sendable {
  let id, name: String
  let active: Bool
}

protocol PartyWriter: Sendable {
  func createParty(_ name: String) async throws
}
extension DashboardRepository: PartyWriter {
  func createParty(_ name: String) async throws {
    try await save("custody/parties", body: ["name": name])
  }
}

@MainActor @Observable
final class PartyDraft {
  var name = "" { didSet { if name != oldValue { message = nil } } }
  private(set) var saving = false
  private(set) var message: String?
  /// The name the API accepts, or nil.
  var valid: String? {
    let text = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return (1...100).contains(text.utf16.count) ? text : nil
  }
  func save(to api: any PartyWriter) async -> String? {
    guard !saving, let text = valid else { return nil }
    saving = true
    message = nil
    defer { saving = false }
    do {
      try await api.createParty(text)
      return text
    } catch APIClient.APIError.conflict {
      message = "Ya tienes un tercero con ese nombre."
    } catch APIClient.APIError.unauthorized {
      message = "Tu sesión venció. Cierra sesión y vuelve a entrar."
    } catch {
      message = "No pudimos guardarlo. Revisa la conexión e inténtalo de nuevo."
    }
    return nil
  }
}

struct PartySheet: View {
  let model: DashboardModel
  let saved: (String) -> Void
  @State private var draft = PartyDraft()
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PepperSheet(
      title: "Agregar tercero", action: "Agregar tercero", saving: draft.saving,
      disabled: draft.valid == nil, message: draft.message,
      submit: {
        Task {
          guard let name = await draft.save(to: model.repository) else { return }
          saved(name)
          dismiss()
          await model.reload()
        }
      }
    ) {
      PepperRow(label: "Nombre") {
        TextField("Consultorio", text: $draft.name).focused($focused).submitLabel(.done)
          .textInputAutocapitalization(.words).accessibilityLabel("Nombre del tercero")
      }
      Text("Su dinero se muestra aparte y no se suma al tuyo.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
    }
    .presentationDetents([.medium, .large])
    .onAppear { focused = true }
  }
}

extension Dashboard {
  /// Registered beneficiaries that hold no money now.
  var idleParties: [Party] {
    let holding = Set((custody ?? []).compactMap(\.party_id))
    return (parties ?? []).filter { $0.active && !holding.contains($0.id) }
  }
}

struct PartyMoney: View {
  let data: Dashboard
  var body: some View {
    if let custody = data.custody {
      if !custody.isEmpty || !data.idleParties.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          Text("Dinero de terceros").font(.subheadline.bold()).foregroundStyle(
            Color.welcomeCaption)
          ForEach(Array(custody.enumerated()), id: \.offset) { _, item in
            LabeledContent {
              Text(item.amount.text(item.currency)).bold()
            } label: {
              Text(item.title).bold()
              Text(item.account_name)
            }
            Divider()
          }
          ForEach(data.idleParties) { party in
            LabeledContent {
              Text("Sin dinero guardado").font(.subheadline)
            } label: {
              Text(party.name).bold()
            }
            Divider()
          }
        }
      }
    } else {
      Text("No se pudo consultar el dinero de terceros.").foregroundStyle(.secondary)
    }
  }
}
