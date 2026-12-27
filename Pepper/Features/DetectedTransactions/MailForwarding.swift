import CryptoKit
import Foundation
import Observation

/// Private address where the owner's mail account forwards the bank notices.
struct MailForwarding: Decodable, Equatable, Sendable {
  let available: Bool
  let address: String?
  /// Gmail sends it to the address to confirm the forwarding.
  let gmail_link: String?
  let gmail_filter: String
  let last_received_at: String?
  let last_rejected_at: String?

  /// The address exists and a notice of the bank already arrived.
  var working: Bool { address != nil && last_received_at != nil }

  var confirmation: URL? {
    guard let url = gmail_link.flatMap(URL.init(string:)), url.scheme == "https",
      ["mail.google.com", "mail-settings.google.com"].contains(url.host())
    else { return nil }
    return url
  }
  /// Tells whether this link was already opened, without storing the link itself.
  var confirmationID: String? {
    confirmation.map { url in
      SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }
  }
  var receivedText: String? { last_received_at.map { BankAlert.date($0) } }
  /// The last email could not be proven to come from the bank.
  var rejectedText: String? {
    guard let text = last_rejected_at, let rejected = PottsDecision.date(text) else { return nil }
    if let received = last_received_at.flatMap(PottsDecision.date), received >= rejected {
      return nil
    }
    return BankAlert.date(text)
  }
}

protocol MailForwardingAPI: Sendable {
  func forwarding() async throws -> MailForwarding
  func openForwarding() async throws -> MailForwarding
  func closeForwarding() async throws -> MailForwarding
}

extension DashboardRepository: MailForwardingAPI {
  func forwarding() async throws -> MailForwarding { try await forwarding(nil, "GET") }
  func openForwarding() async throws -> MailForwarding {
    try await forwarding(Data("{}".utf8), "POST")
  }
  func closeForwarding() async throws -> MailForwarding { try await forwarding(nil, "DELETE") }

  private func forwarding(_ payload: Data?, _ method: String) async throws -> MailForwarding {
    #if DEBUG && targetEnvironment(simulator)
      if DemoInbox.active { return await DemoForwarding.shared.answer(method) }
    #endif
    let token = try await PepperSession.shared.bearer()
    let data = try await api.financeData(
      "inbox/address", bearer: token, payload: payload, method: method)
    return try JSONDecoder().decode(MailForwarding.self, from: data)
  }
}

@MainActor @Observable
final class MailForwardingModel {
  private let api: any MailForwardingAPI
  private(set) var status: MailForwarding?
  private(set) var failed = false
  private(set) var saving = false
  private(set) var error: String?
  /// Drops the answer of a read that started before the address changed.
  @ObservationIgnored private var changes = 0

  init(api: any MailForwardingAPI) { self.api = api }

  /// Something may still arrive while the owner sets it up on a computer.
  var waiting: Bool { status?.address != nil && status?.last_received_at == nil }

  func load() async {
    let started = changes
    do {
      let next = try await api.forwarding()
      guard started == changes else { return }
      status = next
      failed = false
    } catch {
      guard started == changes, !Task.isCancelled else { return }
      failed = true
    }
  }

  func follow(every pause: Duration = .seconds(10)) async {
    await load()
    while !Task.isCancelled {
      try? await Task.sleep(for: pause)
      if !Task.isCancelled, waiting, !saving { await load() }
    }
  }

  func open() async {
    await change("No pudimos crear tu dirección. Inténtalo de nuevo.") {
      try await $0.openForwarding()
    }
  }
  func close() async {
    await change("No pudimos desactivar tu dirección. Inténtalo de nuevo.") {
      try await $0.closeForwarding()
    }
  }

  private func change(
    _ message: String, _ run: (any MailForwardingAPI) async throws -> MailForwarding
  ) async {
    guard !saving else { return }
    saving = true
    error = nil
    changes += 1
    defer { saving = false }
    do {
      status = try await run(api)
      failed = false
    } catch APIClient.APIError.unauthorized {
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
    } catch APIClient.APIError.conflict {
      error = "Recibir avisos por correo todavía no está disponible."
    } catch {
      self.error = message
    }
  }
}

#if DEBUG && targetEnvironment(simulator)
  /// The link arrives on the first read after the address exists.
  actor DemoForwarding {
    static let shared = DemoForwarding()
    private var address = ProcessInfo.processInfo.environment["PEPPER_TEST_MAIL_ADDRESS"]
    private var link: String?
    private var received = ProcessInfo.processInfo.environment["PEPPER_TEST_MAIL_ADDRESS"] == nil
      ? nil : ProcessInfo.processInfo.environment["PEPPER_TEST_MAIL_RECEIVED"]

    func answer(_ method: String) -> MailForwarding {
      switch method {
      case "POST":
        address = "demo7k2mxq4t@popps.app"
        received = ProcessInfo.processInfo.environment["PEPPER_TEST_MAIL_RECEIVED"]
      case "DELETE": (address, link, received) = (nil, nil, nil)
      default: if address != nil, received == nil { link = link ?? "https://mail.google.com/mail/vf-" + UUID().uuidString }
      }
      return MailForwarding(
        available: true, address: address, gmail_link: link,
        gmail_filter: "from:(avisos@banco.example OR alertas@banco.example)",
        last_received_at: received, last_rejected_at: nil)
    }
  }
#endif
