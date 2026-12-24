import XCTest

@testable import Pepper

private actor FakeForwarding: MailForwardingAPI {
  private(set) var calls: [String] = []
  private var answers: [Result<MailForwarding, Error>]
  init(_ answers: [Result<MailForwarding, Error>]) { self.answers = answers }

  private func next(_ call: String) throws -> MailForwarding {
    calls.append(call)
    return try (answers.count > 1 ? answers.removeFirst() : answers[0]).get()
  }
  func forwarding() async throws -> MailForwarding { try next("read") }
  func openForwarding() async throws -> MailForwarding { try next("open") }
  func closeForwarding() async throws -> MailForwarding { try next("close") }
}

@MainActor
final class MailForwardingTests: XCTestCase {
  /// Same shape as the answer of inbox/address.
  private func status(
    address: String? = "abc@popps.app", link: String? = nil, received: String? = nil,
    rejected: String? = nil
  ) throws -> MailForwarding {
    func text(_ value: String?) -> String { value.map { "\"\($0)\"" } ?? "null" }
    return try JSONDecoder().decode(
      MailForwarding.self,
      from: Data(
        """
        {"available":true,"address":\(text(address)),"gmail_link":\(text(link)),
        "gmail_filter":"from:(a@b.example)","senders":["a@b.example"],
        "last_received_at":\(text(received)),"last_rejected_at":\(text(rejected))}
        """.utf8))
  }

  func testOpensAndClosesTheAddress() async throws {
    let api = FakeForwarding([
      .success(try status(address: nil)), .success(try status()),
      .success(try status(address: nil)),
    ])
    let model = MailForwardingModel(api: api)
    await model.load()
    XCTAssertNil(model.status?.address)
    XCTAssertFalse(model.waiting)
    await model.open()
    XCTAssertEqual(model.status?.address, "abc@popps.app")
    XCTAssertTrue(model.waiting)
    await model.close()
    XCTAssertNil(model.status?.address)
    let calls = await api.calls
    XCTAssertEqual(calls, ["read", "open", "close"])
  }

  func testFollowsUntilTheFirstNoticeArrives() async throws {
    let api = FakeForwarding([
      .success(try status()), .failure(URLError(.timedOut)), .success(try status(link: "https://mail.google.com/mail/vf-a")),
      .success(try status(received: "2026-12-23T18:00:00.000Z")),
    ])
    let model = MailForwardingModel(api: api)
    let task = Task { await model.follow(every: .milliseconds(5)) }
    for _ in 0..<400 where model.status?.last_received_at == nil {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertFalse(model.waiting)
    XCTAssertFalse(model.failed)
    try await Task.sleep(for: .milliseconds(60))
    task.cancel()
    let calls = await api.calls
    XCTAssertEqual(calls.count, 4)
  }

  func testOpensOnlyGmailLinks() throws {
    let link = "https://mail.google.com/mail/vf-%5BANGjdJ9%5D-Ab_c1"
    XCTAssertEqual(try status(link: link).confirmation?.absoluteString, link)
    for bad in ["http://mail.google.com/mail/vf-a", "https://mail.google.com.evil.example/vf-a"] {
      XCTAssertNil(try status(link: bad).confirmation)
    }
    XCTAssertNil(try status().confirmation)
    // A new link from Gmail has to be opened again.
    XCTAssertEqual(try status(link: link).confirmationID, try status(link: link).confirmationID)
    XCTAssertNotEqual(
      try status(link: link).confirmationID, try status(link: link + "2").confirmationID)
    XCTAssertNil(try status().confirmationID)
  }

  func testExplainsWhatFailed() async throws {
    let cases: [(Error, String)] = [
      (APIClient.APIError.conflict, "todavía no está disponible"),
      (APIClient.APIError.unauthorized, "Tu sesión venció"),
      (URLError(.notConnectedToInternet), "No pudimos crear"),
    ]
    for (error, text) in cases {
      let model = MailForwardingModel(api: FakeForwarding([.failure(error)]))
      await model.open()
      XCTAssertEqual(model.error?.contains(text), true, text)
      XCTAssertFalse(model.saving)
    }
    let model = MailForwardingModel(api: FakeForwarding([.failure(URLError(.timedOut))]))
    await model.load()
    XCTAssertTrue(model.failed)
  }

  func testWarnsOnlyAboutTheLastEmail() throws {
    let early = "2026-12-20T18:00:00.000Z"
    let late = "2026-12-21T18:00:00.000Z"
    XCTAssertNotNil(try status(rejected: early).rejectedText)
    XCTAssertNotNil(try status(received: early, rejected: late).rejectedText)
    XCTAssertNil(try status(received: late, rejected: early).rejectedText)
    XCTAssertNil(try status().rejectedText)
  }
}
