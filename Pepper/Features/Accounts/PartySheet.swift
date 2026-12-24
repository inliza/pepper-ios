import Observation
import SwiftUI

/// A person or business whose money the user keeps.
struct Party: Decodable, Identifiable, Sendable {
  let id, name: String
  let active: Bool
}

protocol PartyWriter: Sendable {
  func createParty(_ name: String) async throws -> Party
}
extension DashboardRepository: PartyWriter {
  func createParty(_ name: String) async throws -> Party {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest"),
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_CREATE_PARTY"]
      {
        return try JSONDecoder().decode(Party.self, from: Data(json.utf8))
      }
    #endif
    return try await read("custody/parties", body: ["name": name])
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
  func save(to api: any PartyWriter) async -> Party? {
    guard !saving, let text = valid else { return nil }
    saving = true
    message = nil
    defer { saving = false }
    do {
      return try await api.createParty(text)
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
      title: "Agregar tercero", saving: draft.saving, message: draft.message
    ) {
      PepperRow(label: "Nombre") {
        TextField("Consultorio", text: $draft.name).focused($focused).submitLabel(.done)
          .onSubmit(submit)
          .textInputAutocapitalization(.words).accessibilityLabel("Nombre del tercero")
      }
      Text("Su dinero se muestra aparte y no se suma al tuyo.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
      // Next to the field, not pinned above the keyboard: the button must not move under a tap.
      Button("Agregar tercero", action: submit)
        .buttonStyle(PepperPrimaryButton())
        .disabled(draft.valid == nil).opacity(draft.valid == nil ? 0.55 : 1)
        .padding(.top, 24)
    }
    .presentationDetents([.large])
    .onAppear { focused = true }
  }

  private func submit() {
    Task {
      guard let party = await draft.save(to: model.repository) else { return }
      saved(party.name)
      dismiss()
      await model.reload()
      var parties = model.data?.parties ?? []
      if !parties.contains(where: { $0.id == party.id }) {
        parties.append(party)
        model.data?.parties = parties
      }
    }
  }
}

struct PartyBalance: Identifiable {
  struct ID: Hashable {
    let currency: String
    let account: String
  }

  let id: ID
  let accountName: String
  let amount: Amount
}

struct PartyMoneyGroup: Identifiable {
  enum ID: Hashable {
    case party(String)
    case unidentified
  }

  let id: ID
  let name: String
  let balances: [PartyBalance]
}

extension Dashboard {
  var partyMoneyGroups: [PartyMoneyGroup] {
    let parties = parties ?? []
    let rows = Dictionary(grouping: custody ?? []) { row -> PartyMoneyGroup.ID in
      guard row.kind != "pending", let id = row.party_id else { return .unidentified }
      return .party(id)
    }
    let active = Set(parties.filter(\.active).map { PartyMoneyGroup.ID.party($0.id) })
    return active.union(rows.keys).map { id in
      let balances = rows[id] ?? []
      let name: String
      switch id {
      case .party(let partyID):
        name = parties.first(where: { $0.id == partyID })?.name
          ?? balances.first?.title ?? "Por identificar"
      case .unidentified:
        name = "Por identificar"
      }

      let byAccountAndCurrency = Dictionary(grouping: balances) { row in
        PartyBalance.ID(currency: row.currency, account: row.account_id ?? row.account_name)
      }
      let totals = byAccountAndCurrency.compactMap { id, entries -> PartyBalance? in
        guard let accountName = entries.first?.account_name else { return nil }
        let total = entries.reduce(Decimal.zero) { $0 + $1.amount.value }
        guard total != 0 else { return nil }
        return PartyBalance(id: id, accountName: accountName, amount: Amount(value: total))
      }.sorted {
        ($0.id.currency, $0.accountName, $0.id.account) < ($1.id.currency, $1.accountName, $1.id.account)
      }
      return PartyMoneyGroup(id: id, name: name, balances: totals)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

struct PartyMoney: View {
  let data: Dashboard
  var body: some View {
    if data.custody != nil {
      let groups = data.partyMoneyGroups
      if !groups.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Dinero de terceros").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Text("Está en tu cuenta, pero no es tuyo.")
              .font(.subheadline).foregroundStyle(Color.welcomeCaption)
          }
          ForEach(groups) { group in
            HStack(alignment: .top, spacing: 12) {
              HomeIllustration(asset: "PepperTab-person", size: 44)
                .background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 14))
              VStack(alignment: .leading, spacing: 5) {
                Text(group.name).font(.headline)
                if group.balances.isEmpty {
                  Text("Sin dinero guardado").font(.subheadline).foregroundStyle(Color.welcomeCaption)
                }
                ForEach(group.balances) { balance in
                  LabeledContent(balance.accountName) {
                    Text(balance.amount.text(balance.id.currency)).bold().foregroundStyle(Color.ink)
                  }.font(.subheadline)
                }
              }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.vertical, 4)
            if group.id != groups.last?.id { Divider() }
          }
        }
      }
    } else {
      Text("No se pudo consultar el dinero de terceros.").foregroundStyle(Color.welcomeCaption)
    }
  }
}
