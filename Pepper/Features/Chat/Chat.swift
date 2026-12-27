import SwiftUI

struct PottsThread: Decodable, Identifiable, Sendable {
  let conversation_id: UUID
  let preview: String
  var id: UUID { conversation_id }
}
struct PottsTurn: Decodable, Sendable {
  let message, answer: String
  /// Only in the last turn that shows it, with its current state.
  let proposal: PottsDecision?
}
struct PottsDecision: Decodable, Sendable {
  let proposal_id: UUID
  var state: String
  var operation: String?
  var args: PottsFields?
  var references: [String: String]?
  var expires_at: String?
  var result: PottsFields?
  enum CodingKeys: String, CodingKey {
    case proposal_id, state, operation, args, references, expires_at, result
  }
  init(proposal_id: UUID, state: String) {
    self.proposal_id = proposal_id
    self.state = state
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    proposal_id = try c.decode(UUID.self, forKey: .proposal_id)
    state = try c.decode(String.self, forKey: .state)
    operation = try? c.decode(String.self, forKey: .operation)
    args = try? c.decode(PottsFields.self, forKey: .args)
    result = try? c.decode(PottsFields.self, forKey: .result)
    references = try? c.decode([String: String].self, forKey: .references)
    expires_at = try? c.decode(String.self, forKey: .expires_at)
  }
}
struct PottsReply: Decodable, Sendable {
  let conversation_id, proposal_id: UUID?
  let answer: String
  let replaces: PottsDecision?
  let proposal: PottsDecision?
  let details: [String]
  let choices: [Wallet]
  let allowNone: Bool
  enum CodingKeys: String, CodingKey {
    case needs, replaces, conversation_id, proposal_id, answer, proposal, action, data,
      account_choices
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    conversation_id = try c.decodeIfPresent(UUID.self, forKey: .conversation_id)
    proposal_id = try c.decodeIfPresent(UUID.self, forKey: .proposal_id)
    replaces = try c.decodeIfPresent(PottsDecision.self, forKey: .replaces)
    proposal = try c.decodeIfPresent(PottsDecision.self, forKey: .proposal)
    choices = try c.decodeIfPresent([Wallet].self, forKey: .account_choices) ?? []
    answer = try c.decode(String.self, forKey: .answer)
    allowNone =
      (try? c.decode(String.self, forKey: .needs)) == "account_id"
      && answer.localizedCaseInsensitiveContains("ninguna")
    switch try c.decodeIfPresent(String.self, forKey: .action) {
    case "accounts":
      details =
        (try? c.decode([Wallet].self, forKey: .data))?.map { $0.name + " · " + $0.amountLabel }
        ?? []
    case "commitments":
      details =
        (try? c.decode([Payment].self, forKey: .data))?.map {
          $0.due_date + " · " + $0.description + " · " + $0.remaining.text($0.currency)
        } ?? []
    case "transactions":
      details =
        (try? c.decode([Movement].self, forKey: .data))?.map {
          $0.description + " · " + $0.amount.text($0.currency)
        } ?? []
    default: details = []
    }
  }
}
protocol PottsAPI: Sendable {
  func ask(_ message: String, in thread: UUID?) async throws -> PottsReply
  func decide(_ id: UUID, confirm: Bool) async throws -> PottsDecision
}
extension DashboardRepository: PottsAPI {
  func conversations() async throws -> [PottsThread] {
    if let demo: [PottsThread] = try demoChat("PEPPER_CHAT_THREADS") { return demo }
    return try await read("agent/conversations")
  }
  func conversation(_ id: UUID) async throws -> [PottsTurn] {
    if let demo: [PottsTurn] = try demoChat("PEPPER_CHAT_TURNS") { return demo }
    return try await read("agent/conversations/" + id.uuidString.lowercased())
  }
  private func demoChat<T: Decodable>(_ key: String) throws -> T? {
    #if DEBUG && targetEnvironment(simulator)
      let process = ProcessInfo.processInfo
      if process.arguments.contains("-PepperDemoUITest"), let json = process.environment[key] {
        return try JSONDecoder().decode(T.self, from: Data(json.utf8))
      }
    #endif
    return nil
  }
  func ask(_ message: String, in thread: UUID?) async throws -> PottsReply {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest"),
        let json = ProcessInfo.processInfo.environment[
          thread == nil ? "PEPPER_CHAT_FIRST" : "PEPPER_CHAT_EDIT"]
      {
        return try JSONDecoder().decode(PottsReply.self, from: Data(json.utf8))
      }
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        // Long enough to see Pepper think, as with a real account.
        try await Task.sleep(for: .seconds(2))
        let answer = "Esta es la versión de ejemplo y aquí no estoy conectado. Abre la app con tu cuenta para preguntarme."
        return try JSONDecoder().decode(
          PottsReply.self, from: JSONEncoder().encode(["answer": answer]))
      }
    #endif
    var body = ["message": message]
    body["conversation_id"] = thread?.uuidString.lowercased()
    return try await read("agent/messages", body: body)
  }
  func decide(_ id: UUID, confirm: Bool) async throws -> PottsDecision {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest"),
        let json = ProcessInfo.processInfo.environment["PEPPER_CHAT_DECIDE"]
      {
        return try JSONDecoder().decode(PottsDecision.self, from: Data(json.utf8))
      }
    #endif
    return try await read(
      "agent/proposals/decision",
      body: ["proposal_id": id.uuidString.lowercased(), "decision": confirm ? "confirm" : "cancel"])
  }
}

@MainActor @Observable final class PottsChat {
  struct Exchange: Identifiable {
    let id = UUID()
    let message: String
    var answer: String = ""
    var choices: [Wallet] = []
    var allowNone = false
    var proposal: PottsDecision?
    var changed: PottsEdit?
    var notice: String?
  }
  var turns: [Exchange] = []
  var thread: UUID?
  var draft = ""
  var busy = false
  var status = "Pensando…"
  var hasError: Bool { error != nil || turns.last?.notice != nil }
  var thinking: Bool { busy || hasError }
  var error: String?
  var input: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
  var canSend: Bool { !busy && (1...1000).contains(input.utf16.count) }
  func reset() {
    guard !busy else { return }
    thread = nil
    turns = []
    draft = ""
    error = nil
  }
  /// Continues a saved conversation. What was pending can still be confirmed.
  func resume(_ id: UUID, _ saved: [PottsTurn]) {
    thread = id
    draft = ""
    error = nil
    turns = saved.map { Exchange(message: $0.message, answer: $0.answer, proposal: $0.proposal) }
  }
  func send(_ api: any PottsAPI, selected: Wallet? = nil) async {
    guard !busy else { return }
    if let selected {
      draft =
        selected.name + (selected.last_four_digits.map { " · " + $0 } ?? "") + " · "
        + selected.currency
    }

    guard canSend else { return }
    let question = input
    status = "Pensando…"
    busy = true
    error = nil
    draft = ""
    turns.append(Exchange(message: question))
    defer { busy = false }
    do {
      let result = try await api.ask(question, in: thread)
      thread = result.conversation_id ?? thread
      turns[turns.count - 1].choices = result.choices
      turns[turns.count - 1].allowNone = result.allowNone
      if let old = result.replaces {
        for i in turns.indices where turns[i].proposal?.proposal_id == old.proposal_id {
          turns[i].proposal?.state = result.proposal == nil ? "cancelled" : "replaced"
        }
      }
      let proposal = result.proposal
      turns[turns.count - 1].answer = ([result.answer] + result.details).joined(separator: "\n\n")
      if let proposal, proposal.proposal_id == result.proposal_id {
        // The same one again: only the newest message keeps the buttons.
        for i in turns.indices where turns[i].proposal?.proposal_id == proposal.proposal_id {
          turns[i].proposal = nil
        }
        turns[turns.count - 1].proposal = proposal
      }
    } catch {
      turns.removeLast()
      draft = question
      self.error = "No recibí respuesta. Revisa el historial antes de volver a enviar."
    }
  }
  func correct(_ id: UUID, field: PottsEdit, value: String, date: Date, api: any PottsAPI) async
    -> Bool
  {
    guard !busy, let thread, let i = turns.indices.last, let current = turns[i].proposal,
      current.proposal_id == id, current.available,
      current.rows(data: nil).contains(where: { $0.edit == field }),
      let phrase = field.phrase(value, currency: current.currency, date: date)
    else { return false }
    status = "Guardando…"
    busy = true
    error = nil
    turns[i].notice = nil
    defer { busy = false }
    do {
      let reply = try await api.ask(phrase, in: thread)
      guard let next = reply.proposal, next.available, next.proposal_id != id,
        next.operation == current.operation,
        reply.conversation_id == nil || reply.conversation_id == thread,
        reply.proposal_id == nil || reply.proposal_id == next.proposal_id
      else {
        turns[i].notice = reply.answer
        return false
      }
      for j in turns.indices where j != i && turns[j].proposal?.proposal_id == id {
        turns[j].proposal?.state = "replaced"
      }
      turns[i].proposal = next
      turns[i].answer = reply.answer
      let old = current.rows(data: nil).first { $0.edit == field }
      let new = next.rows(data: nil).first { $0.edit == field }
      turns[i].changed =
        old?.raw != new?.raw
          || (field == .institution
            && current.args?.str("institution_id") != next.args?.str("institution_id"))
        ? field : nil
      return true
    } catch {
      turns[i].notice = "No pudimos guardar la corrección. Inténtalo de nuevo."
      return false
    }
  }
  func decide(_ id: UUID, confirm: Bool, api: any PottsAPI) async -> Bool {
    guard !busy,
      turns.contains(where: { $0.proposal?.proposal_id == id && $0.proposal?.available == true })
    else { return false }
    status = confirm ? "Guardando…" : "Cancelando…"
    busy = true
    error = nil
    defer { busy = false }
    do {
      let result = try await api.decide(id, confirm: confirm)
      guard result.proposal_id == id else { throw APIClient.APIError.invalidResponse }
      for i in turns.indices where turns[i].proposal?.proposal_id == id {
        turns[i].proposal = result
      }
      return result.state == "completed"
    } catch {
      self.error = "No pude verificar el resultado. Revisa tus movimientos antes de reintentar."
      return false
    }
  }
}

struct PottsView: View {
  let dashboard: DashboardModel
  let name: String
  let navigate: (PottsDestination) -> Void
  @Environment(\.colorScheme) var scheme
  var surface: Color { scheme == .dark ? .pepperMint : .white }
  func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 4) {
        PottsFace(thinking: chat.hasError, still: true)
        Text("Pepper").bold().foregroundStyle(Color.pepper)
      }
      content()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(20).background(
      surface, in: RoundedRectangle(cornerRadius: 24))
  }
  @ViewBuilder func reply(_ turn: PottsChat.Exchange) -> some View {
    card {
      if turn.proposal != nil {
        PottsProposalCard(
          turn: turn, chat: chat, dashboard: dashboard, name: name, navigate: navigate)
      } else {
        Text(turn.answer).textSelection(.enabled)
        if turn.id == chat.turns.last?.id && (!turn.choices.isEmpty || turn.allowNone) {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 135))]) {
            ForEach(turn.choices, id: \.key) { item in
              Button {
                focused = false
                Task { await chat.send(dashboard.repository, selected: item) }
              } label: {
                Text(
                  item.name + (item.last_four_digits.map { " · " + $0 } ?? "") + " · "
                    + item.currency
                ).font(.subheadline).foregroundStyle(Color.pepper).padding(12).frame(
                  maxWidth: .infinity, minHeight: 44
                ).overlay(Capsule().stroke(Color.pepper.opacity(0.28)))
              }.disabled(chat.busy)
            }
            if turn.allowNone {
              Button {
                focused = false
                chat.draft = "ninguna"
                Task { await chat.send(dashboard.repository) }
              } label: {
                Text("Ninguna en específico").font(.subheadline).foregroundStyle(
                  Color.pepper
                ).padding(12).frame(maxWidth: .infinity, minHeight: 44).overlay(
                  Capsule().stroke(Color.pepper.opacity(0.28)))
              }.disabled(chat.busy)
            }
          }
        }
      }
    }
  }
  let chat: PottsChat
  let suggestions: [String]
  let expand: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var history = false
  @State private var threads: [PottsThread]?
  @State private var historyError = false
  @FocusState private var focused: Bool
  var body: some View {
    @Bindable var chat = chat
    VStack(spacing: 12) {
      HStack(spacing: 4) {
        PottsFace(thinking: false)
        Text("Pepper").font(.title.bold())
        Spacer()
        Button {
          history = true
        } label: {
          Image(systemName: "text.alignleft").frame(width: 44, height: 44)
        }.accessibilityLabel("Historial").disabled(chat.busy)

        Button {
          chat.reset()
        } label: {
          Image(systemName: "square.and.pencil").frame(width: 44, height: 44)
        }.accessibilityLabel("Nueva conversación").disabled(chat.busy)
        Button {
          dismiss()
        } label: {
          Image(systemName: "xmark").frame(width: 44, height: 44)
        }.accessibilityLabel("Cerrar Pepper")
      }.padding(.horizontal, 16).padding(.top, 14)
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            if chat.turns.isEmpty {
              card {
                Text("Hola, \(name). ¿En qué te ayudo?")
                ForEach(
                  suggestions, id: \.self
                ) { prompt in
                  Button {
                    chat.draft = prompt
                    focused = true
                  } label: {
                    HStack {
                      Text(prompt).multilineTextAlignment(.leading)
                      Spacer()
                      Image(systemName: "chevron.right").foregroundStyle(Color.pepper)
                    }.padding(.vertical, 10).frame(minHeight: 44)
                  }.accessibilityLabel(prompt)
                  Divider()
                }
              }
            }
            ForEach(chat.turns) { turn in
              Text(turn.message).foregroundStyle(.white).padding(14).background(
                Color(red: 0.15, green: 0.4, blue: 0.34),
                in: UnevenRoundedRectangle(
                  topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 5,
                  topTrailingRadius: 22)
              ).frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 38)
              if !turn.answer.isEmpty || turn.proposal != nil {
                reply(turn)
              }
            }
            if chat.busy {
              HStack {
                PottsFace(thinking: true)
                Text(chat.status).foregroundStyle(.secondary)
              }
            }
            if let error = chat.error {
              HStack {
                PottsFace(thinking: true, still: true)
                Text(error).foregroundStyle(Color.pepperError)
              }
            }
            Color.clear.frame(height: 1).id("end")
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
        }.scrollDismissesKeyboard(.interactively)
          .onAppear { if !chat.turns.isEmpty { proxy.scrollTo("end", anchor: .bottom) } }
          .onChange(of: focused) { _, active in if active { expand() } }
          .onChange(of: chat.busy) { _, active in
            if active {
              expand()
              UIAccessibility.post(notification: .announcement, argument: chat.status)
            }
            proxy.scrollTo("end", anchor: .bottom)
          }
      }
      if chat.input.utf16.count > 1000 { Text("Máximo 1,000 caracteres").font(.caption) }
      HStack {
        TextField("Escribe a Pepper", text: $chat.draft, axis: .vertical).lineLimit(1...5)
          .focused($focused).disabled(chat.busy)
        Button {
          focused = false
          Task { await chat.send(dashboard.repository) }
        } label: {
          Image(systemName: "arrow.up").font(.title3).frame(width: 40, height: 40)
        }.accessibilityLabel("Enviar").disabled(!chat.canSend)
      }.padding(.leading, 18).padding(8).background(
        surface, in: RoundedRectangle(cornerRadius: 26)
      ).padding(.horizontal, 16).padding(.bottom, 6)
    }.foregroundStyle(Color.ink).background(
      (scheme == .dark ? Color.welcomeBackground : Color(red: 0.945, green: 0.95, blue: 0.97))
        .ignoresSafeArea()
    )
    .sheet(isPresented: $history) {
      PepperSheet(title: "Conversaciones recientes") {
        if historyError {
          HStack {
            PottsFace(thinking: true, still: true)
            Text("No se pudo cargar el historial.")
          }
        } else if let threads {
          if threads.isEmpty { Text("Todavía no hay conversaciones.") }
          ForEach(threads) { item in
            Button {
              open(item.id)
            } label: {
              HStack {
                Text(item.preview).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right")
              }.padding(.vertical, 16)
            }.disabled(chat.busy)
            Divider()
          }
        } else {
          ProgressView()
        }
      }.task {
        threads = nil
        historyError = false
        do { threads = try await dashboard.repository.conversations() } catch {
          historyError = true
        }
      }
    }
  }
  func open(_ id: UUID) {
    guard !chat.busy else { return }
    chat.status = "Cargando conversación…"
    chat.busy = true
    Task {
      defer { chat.busy = false }
      do {
        chat.resume(id, try await dashboard.repository.conversation(id))
        history = false
      } catch { historyError = true }
    }
  }
}
