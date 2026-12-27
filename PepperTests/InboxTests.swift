import XCTest

@testable import Pepper

private actor FakeInbox: InboxAPI {
  private(set) var prepared: [AlertReview] = []
  private(set) var confirmed: [UUID] = []
  private(set) var pages: [String] = []
  private var failures: [Error]
  private var prepareFailure: Error?
  private let lists: [String: Alerts]

  init(lists: [String: Alerts] = [:], failures: [Error] = [], prepareFailure: Error? = nil) {
    self.lists = lists
    self.failures = failures
    self.prepareFailure = prepareFailure
  }
  func alerts(status: String, page: Int) async throws -> Alerts {
    let key = status + "-" + String(page)
    pages.append(key)
    return lists[key] ?? Alerts(items: [], has_more: false)
  }
  func prepare(_ review: AlertReview) async throws -> UUID {
    if let prepareFailure { throw prepareFailure }
    prepared.append(review)
    return UUID()
  }
  func confirm(_ proposal: UUID) async throws {
    confirmed.append(proposal)
    if !failures.isEmpty { throw failures.removeFirst() }
  }
}

@MainActor
final class InboxTests: XCTestCase {
  private let now = PottsDecision.date("2026-12-23T18:00:00Z")!

  /// Same shape as the answer of inbox/list.
  private func alert(
    code: String = "ABCD1234", draft: String? = nil, extraction: String = "rules",
    kind: String = "bank", missing: String = "[]", duplicates: String = "[]"
  ) throws -> BankAlert {
    let fields =
      draft
      ?? #"{"kind":"expense","amount":"1250.55","currency":"DOP","last_four":"1911","account_id":"a","description":"Tienda Verde","occurred_at":"2025-12-20T22:10:00-04:00"}"#
    let account =
      missing.contains("account_id")
      ? "null" : #"{"id":"a","name":"Diaria","kind":"\#(kind)","last_four_digits":"1911"}"#
    return try JSONDecoder().decode(
      BankAlert.self,
      from: Data(
        """
        {"code":"\(code)","bank":"BPD","version":2,"status":"pending","draft":\(fields),
        "extraction":"\(extraction)","transaction_id":null,"created_at":"2026-12-23T01:00:00.000Z",
        "source":"manual_unverified","account":\(account),"candidates":[],"missing":\(missing),
        "pending_matches":[],"possible_duplicates":\(duplicates)}
        """.utf8))
  }
  private let duplicate =
    #"[{"id":"t","kind":"expense","description":"Manual","amount":"1250.55","currency":"DOP","occurred_at":"2025-12-21T02:09:00.000Z"}]"#
  private func income() throws -> BankAlert {
    try alert(
      draft:
        #"{"kind":"income","amount":"340.00","currency":"DOP","description":"Trabajo","occurred_at":"2025-12-19T12:00:00-04:00"}"#)
  }
  private func json(_ value: some Encodable) throws -> NSDictionary {
    try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? NSDictionary)
  }

  func testAlertShowsItsDataAndWhatBlocksIt() throws {
    let ready = try alert()
    XCTAssertEqual(ready.amountText, "− RD$1,250.55")
    XCTAssertEqual(ready.accountText, "Diaria ·· 1911")
    XCTAssertNil(ready.blocker(now: now))
    XCTAssertTrue(BankAlert.date("2025-12-21T02:10:00Z", now: now).hasPrefix("20 dic 2025 · 10:10"))
    XCTAssertTrue(BankAlert.date("2026-12-21T02:10:00Z", now: now).hasPrefix("20 dic · 10:10"))
    XCTAssertFalse(ready.hasMatches)
    XCTAssertTrue(try alert(duplicates: duplicate).hasMatches)

    let partial = try alert(
      draft: #"{"amount":"70.00","currency":"DOP","last_four":"0000"}"#,
      missing: #"["kind","account_id"]"#)
    XCTAssertEqual(partial.blocker(now: now), "Falta tipo y cuenta")
    XCTAssertEqual(partial.title, "Aviso sin comercio")
    XCTAssertEqual(partial.accountText, "·· 0000")

    XCTAssertNotNil(try alert(extraction: "unsupported").blocker(now: now))
    XCTAssertNotNil(ready.blocker(now: Date(timeIntervalSince1970: 0)))
    XCTAssertNil(try income().blocker(now: now))
    let card = try alert(
      draft:
        #"{"kind":"income","amount":"5","currency":"DOP","description":"x","occurred_at":"2025-12-19T12:00:00-04:00"}"#,
      kind: "credit_card")
    XCTAssertNotNil(card.blocker(now: now))
  }

  func testDebitCardAndOwnTransferExplainThemselves() throws {
    let debit = try alert(
      draft:
        #"{"kind":"expense","amount":"20.00","currency":"USD","card":"4321","description":"Tienda","occurred_at":"2025-12-19T12:00:00-04:00"}"#,
      missing: #"["account_id"]"#)
    XCTAssertEqual(debit.accountText, "Tarjeta ·· 4321")
    XCTAssertEqual(debit.blocker(now: now), "Falta cuenta")

    let own = try alert(
      draft: #"{"amount":"1500.00","currency":"DOP","last_four":"1911","transfer":"own"}"#,
      extraction: "unsupported", missing: #"["kind"]"#)
    XCTAssertTrue(own.isUnsupported)
    XCTAssertEqual(own.blocker(now: now)?.contains("entre tus cuentas"), true)
  }

  func testReviewsOnlyDeclareWhatTheOwnerConfirmed() throws {
    XCTAssertEqual(
      try json(AlertReview.accept(alert())),
      ["code": "ABCD1234", "version": 2, "decision": "accept"])
    XCTAssertEqual(
      try json(AlertReview.accept(alert(duplicates: duplicate))),
      ["code": "ABCD1234", "version": 2, "decision": "accept", "distinct": true])
    XCTAssertEqual(
      try json(AlertReview.accept(income())),
      ["code": "ABCD1234", "version": 2, "decision": "accept", "personal": true])
    XCTAssertEqual(
      try json(AlertReview.accept(alert(), concept: AlertDraft.concept(" Regalo ", from: nil))),
      ["code": "ABCD1234", "version": 2, "decision": "accept", "changes": ["concept": "Regalo"]])
    XCTAssertEqual(AlertDraft.concept("Regalo ", from: "Regalo"), .keep)
    XCTAssertEqual(AlertDraft.concept(" ", from: "Regalo"), .clear)
    XCTAssertEqual(AlertDraft.concept("", from: nil), .keep)
    XCTAssertFalse(AlertDraft.accepts(concept: "Cuenta 123456789"))
    XCTAssertEqual(
      try json(AlertReview.discard(alert())),
      ["code": "ABCD1234", "version": 2, "decision": "discard"])
  }

  func testLinksSayWhatWillHappen() throws {
    func link(_ ref: String, _ amount: String, settles: Bool = true, name: String = "Pago") throws -> NoticeLink {
      try JSONDecoder().decode(
        NoticeLink.self,
        from: Data(
          #"{"ref":\#(ref),"description":"\#(name)","due_on":"2025-12-20","amount":"\#(amount)","currency":"DOP","likely":true,"settles":\#(settles),"category_id":null}"#.utf8))
    }
    let bill = #"{"commitment_id":"c"}"#
    let spent = try alert()
    XCTAssertNil(spent.links, "an older server does not send them")
    XCTAssertNil(spent.gap(from: try link(bill, "1250.55")))
    XCTAssertEqual(spent.gap(from: try link(bill, "1200.55")), "RD$50 más")
    XCTAssertEqual(spent.gap(from: try link(bill, "1350.55")), "RD$100 menos")
    XCTAssertEqual(spent.gap(from: try link(bill, "1350.55", settles: false)), "quedan RD$100")
    XCTAssertEqual(spent.question(about: try link(bill, "1", name: "Luz")), "¿Es tu pago de Luz?")
    XCTAssertEqual(spent.question(about: try link(bill, "1")), "¿Es tu Pago?")
    let deposit = try link(#"{"income_schedule_id":"s","expected_on":"2025-12-20"}"#, "400")
    XCTAssertEqual(try income().gap(from: deposit), "RD$60 menos")
    XCTAssertEqual(try income().question(about: deposit), "¿Es tu Pago?")
    XCTAssertEqual(
      try json(AlertReview.accept(income(), link: deposit.ref)),
      ["code": "ABCD1234", "version": 2, "decision": "accept", "personal": true,
       "link": ["income_schedule_id": "s", "expected_on": "2025-12-20"]])
    XCTAssertEqual(
      try json(AlertReview.accept(spent, link: link(bill, "1").ref)),
      ["code": "ABCD1234", "version": 2, "decision": "accept", "link": ["commitment_id": "c"]])

    var ready = spent
    ready.links = [try link(bill, "1200.55")]
    let payment = NoticeLink.Ref(commitment_id: "c")
    XCTAssertEqual(NoticeChoice(payment, in: [ready]).options.map(\.id), ["ABCD1234"])
    XCTAssertTrue(NoticeChoice(NoticeLink.Ref(commitment_id: "x"), in: [ready]).options.isEmpty)
    var repeated = try alert(duplicates: duplicate)
    repeated.links = ready.links
    XCTAssertTrue(NoticeChoice(payment, in: [repeated]).options.isEmpty, "compare it first")
  }

  func testNoticeNamesTheOtherSide() throws {
    func party(_ name: String) throws -> [String] {
      let party = try alert(
        draft: #"{"kind":"income","amount":"1","currency":"DOP","description":"\#(name)"}"#).party
      return [party.label, party.name]
    }
    XCTAssertEqual(try party("Transferencia de EMPRESA FICTICIA"), ["De", "Empresa Ficticia"])
    XCTAssertEqual(try party("Transferencia a Luis Soto"), ["Para", "Luis Soto"])
    XCTAssertEqual(try party("Honorarios"), ["De", "Honorarios"])
  }

  func testEditSendsOnlyTheDifferences() throws {
    var draft = AlertDraft(try alert(), now: now)
    XCTAssertNil(draft.changes(now: now))
    draft.amount = "1250,55"
    XCTAssertNil(draft.changes(now: now))
    draft.amount = "350"
    draft.merchant = "  Café "
    draft.concept = "Desayuno "
    draft.categoryID = "food"
    XCTAssertEqual(
      try json(XCTUnwrap(draft.changes(now: now))),
      ["amount": "350", "description": "Café", "concept": "Desayuno", "category_id": "food"])

    var categorized = AlertDraft(
      try alert(
        draft:
          #"{"kind":"expense","amount":"5","currency":"DOP","account_id":"a","description":"x","occurred_at":"2025-12-19T12:00:00-04:00","category_id":"food"}"#),
      now: now)
    categorized.categoryID = ""
    categorized.date = try XCTUnwrap(PottsDecision.date("2025-12-20T20:30:00Z"))
    XCTAssertEqual(
      try json(XCTUnwrap(categorized.changes(now: now))),
      ["occurred_at": "2025-12-20T20:30:00Z", "category_id": NSNull()])
  }

  func testOneOfTheTwoNamesIsEnough() throws {
    var draft = AlertDraft(
      try alert(
        draft:
          #"{"kind":"income","amount":"5","currency":"DOP","account_id":"a","description":"Transferencia de EMPRESA FICTICIA","concept":"Clases","occurred_at":"2025-12-19T12:00:00-04:00"}"#),
      now: now)
    XCTAssertEqual([draft.merchantLabel, draft.merchant, draft.concept], ["De", "EMPRESA FICTICIA", "Clases"])
    draft.merchant = "Empresa Nueva"
    XCTAssertEqual(draft.changes(now: now)?.description, .set("Transferencia de Empresa Nueva"))
    draft.merchant = " "
    XCTAssertEqual(draft.changes(now: now)?.description, .clear)
    draft.concept = ""
    XCTAssertNil(draft.changes(now: now))
    draft.merchant = "EMPRESA FICTICIA"
    XCTAssertEqual(try json(XCTUnwrap(draft.changes(now: now))), ["concept": NSNull()])
  }

  func testMovementKeepsItsMerchantApart() throws {
    func movement(_ description: String, _ merchant: String?, kind: String = "expense") throws -> Movement {
      let place = merchant.map { "\"" + $0 + "\"" } ?? "null"
      return try JSONDecoder().decode(
        Movement.self,
        from: Data(
          #"{"id":"m","account_id":"a","currency":"DOP","kind":"\#(kind)","amount":"5","description":"\#(description)","merchant":\#(place),"occurred_at":"2025-12-19T12:00:00-04:00"}"#.utf8))
    }
    let plain = try movement("TIENDA VERDE", "TIENDA VERDE")
    XCTAssertEqual(plain.name, "Tienda Verde")
    XCTAssertNil(plain.place)
    var words = MovementWords(plain)
    XCTAssertEqual([words.merchant, words.concept], ["TIENDA VERDE", ""])
    XCTAssertNil(words.body)
    words.concept = " Regalo "
    XCTAssertEqual(words.body, ["merchant": "TIENDA VERDE", "description": "Regalo"])
    let named = words.applied(to: plain)
    XCTAssertEqual([named.name, named.place?.label, named.place?.name], ["Regalo", "Comercio", "Tienda Verde"])
    words.concept = ""
    words.merchant = ""
    XCTAssertNil(words.body)

    let paid = try movement("Pago mensual", "Transferencia de EMPRESA FICTICIA", kind: "income")
    XCTAssertEqual([paid.place?.label, paid.place?.name], ["De", "Empresa Ficticia"])
    var payer = MovementWords(paid)
    payer.concept = ""
    XCTAssertEqual(payer.applied(to: paid).description, "Transferencia de EMPRESA FICTICIA")
    XCTAssertNil(try movement("Almuerzo", nil).place)
  }

  func testInvalidEditsAreRejected() throws {
    let base = AlertDraft(try alert(), now: now)
    for text in ["", "<b>Hola</b>", "Cuenta 1234 5678", String(repeating: "a", count: 101)] {
      var draft = base
      draft.merchant = text
      XCTAssertNil(draft.changes(now: now), text)
      if !text.isEmpty {
        draft = base
        draft.concept = text
        XCTAssertNil(draft.changes(now: now), text)
      }
    }
    for amount in ["0", "", "1.234", "-5"] {
      var draft = base
      draft.amount = amount
      XCTAssertNil(draft.changes(now: now), amount)
    }
    var future = base
    future.date = now.addingTimeInterval(60)
    XCTAssertNil(future.changes(now: now))
  }

  func testOnlyCompatibleAccountsAndCategoriesAreOffered() throws {
    let banks = try JSONDecoder().decode(
      [BankCatalog.Bank].self,
      from: Data(#"[{"id":"p","name":"Popular","code":"BPD"},{"id":"b","name":"BHD","code":"BHD"}]"#.utf8))
    let wallets = try JSONDecoder().decode(
      [Wallet].self,
      from: Data(
        """
        [{"id":"a","name":"Diaria","kind":"bank","currency":"DOP","institution_id":"p","last_four_digits":"1911"},
        {"id":"card","name":"Visa","kind":"credit_card","currency":"DOP","institution_id":"p","last_four_digits":"1911"},
        {"id":"usd","name":"Dólares","kind":"bank","currency":"USD","institution_id":"p","last_four_digits":"1911"},
        {"id":"digits","name":"Otra","kind":"bank","currency":"DOP","institution_id":"p","last_four_digits":"2222"},
        {"id":"bhd","name":"BHD","kind":"bank","currency":"DOP","institution_id":"b","last_four_digits":"1911"},
        {"id":"cash","name":"Efectivo","kind":"cash","currency":"DOP"}]
        """.utf8))
    var draft = AlertDraft(try alert(), now: now)
    XCTAssertEqual(draft.accounts(wallets, banks: banks).map(\.id), ["a", "card"])
    draft.kind = "income"
    XCTAssertEqual(draft.accounts(wallets, banks: banks).map(\.id), ["a"])
    draft.currency = "USD"
    XCTAssertEqual(draft.accounts(wallets, banks: banks).map(\.id), ["usd"])

    let categories = try JSONDecoder().decode(
      [ExpenseCategory].self,
      from: Data(
        #"[{"id":"1","name":"Comida","kind":"expense"},{"id":"2","name":"Sueldo","kind":"income"},{"id":"3","name":"Otros","kind":"both"}]"#
          .utf8))
    XCTAssertEqual(AlertDraft.categories(categories, kind: "income").map(\.id), ["2", "3"])
  }

  func testAcceptRemovesTheAlertOnce() async throws {
    let item = try alert()
    let api = FakeInbox(lists: ["pending-1": Alerts(items: [item], has_more: false)])
    let model = InboxModel(api: api)
    await model.load()
    let outcome = await model.resolve(.accept(item), success: "Listo")
    XCTAssertEqual(outcome, .done)
    XCTAssertEqual(model.items?.count, 0)
    XCTAssertEqual(model.notice, "Listo")
    let confirmed = await api.confirmed
    XCTAssertEqual(confirmed.count, 1)
  }

  func testLostAnswerRetriesTheSameProposal() async throws {
    let api = FakeInbox(failures: [URLError(.timedOut)])
    let model = InboxModel(api: api)
    let review = AlertReview.accept(try alert())
    let first = await model.resolve(review, success: "Listo")
    XCTAssertEqual(first, .failed)
    XCTAssertNotNil(model.error)
    let second = await model.resolve(review, success: "Listo")
    XCTAssertEqual(second, .done)
    let prepared = await api.prepared
    let confirmed = await api.confirmed
    XCTAssertEqual(prepared.count, 1)
    XCTAssertEqual(confirmed.count, 2)
    XCTAssertEqual(Set(confirmed).count, 1)
  }

  func testChangedAlertIsNotConfirmed() async throws {
    let api = FakeInbox(prepareFailure: APIClient.APIError.conflict)
    let model = InboxModel(api: api)
    let outcome = await model.resolve(.accept(try alert()), success: "Listo")
    XCTAssertEqual(outcome, .changed)
    XCTAssertNil(model.notice)
    let confirmed = await api.confirmed
    XCTAssertTrue(confirmed.isEmpty)
  }

  func testFilterAndPagesKeepEachListApart() async throws {
    let a = try alert(code: "AAAAAAAA")
    let b = try alert(code: "BBBBBBBB")
    let api = FakeInbox(lists: [
      "pending-1": Alerts(items: [a], has_more: true),
      "pending-2": Alerts(items: [a, b], has_more: false),
    ])
    let model = InboxModel(api: api)
    await model.show("pending")
    await model.loadMore()
    XCTAssertEqual(model.items?.map(\.code), ["AAAAAAAA", "BBBBBBBB"])
    XCTAssertFalse(model.hasMore)
    await model.show("accepted")
    XCTAssertEqual(model.items?.count, 0)
    let pages = await api.pages
    XCTAssertEqual(pages, ["pending-1", "pending-2", "accepted-1"])
  }

  func testLinkCompletesWhatTheBankDidNotSay() throws {
    let link = try JSONDecoder().decode(
      NoticeLink.self,
      from: Data(
        #"{"kind":"income","account_id":"u","ref":{"income_schedule_id":"s","expected_on":"2025-12-20"},"description":"Clases","due_on":"2025-12-20","amount":"2000.00","currency":"DOP","likely":true,"settles":true}"#.utf8))
    let bare = try alert(
      draft: #"{"amount":"1800.00","currency":"DOP","occurred_at":"2025-12-20T22:10:00-04:00"}"#,
      missing: #"["kind","description","account_id"]"#)
    XCTAssertEqual(bare.question(about: link), "¿Es tu Clases?")
    var draft = AlertDraft(bare)
    let empty = draft
    XCTAssertNil(draft.changes(now: now))
    draft.fill(from: link)
    XCTAssertEqual(draft.changes(now: now)?.kind, "income")
    XCTAssertEqual(draft.changes(now: now)?.concept, .set("Clases"))
    XCTAssertEqual(draft.changes(now: now)?.description, .keep)
    draft.take(empty)
    XCTAssertEqual([draft.kind, draft.concept], ["", ""])
    var written = AlertDraft(try alert())
    written.fill(from: link)
    XCTAssertEqual([written.kind, written.merchant, written.concept], ["expense", "Tienda Verde", ""])
  }
}
