import Foundation
import Observation

@MainActor @Observable
final class InboxModel {
  enum Outcome { case done, changed, failed }

  private let api: any InboxAPI
  /// Kept while the answer is unknown: confirming the same proposal twice records it only once.
  @ObservationIgnored private var attempt: (review: AlertReview, proposal: UUID)?
  private var page = 1
  @ObservationIgnored private var held: String?
  private(set) var items: [BankAlert]?
  private(set) var hasMore = false
  private(set) var failed = false
  private(set) var loadingMore = false
  private(set) var saving = false
  private(set) var notice: String?
  private(set) var error: String?
  var status = "pending"

  init(api: any InboxAPI) { self.api = api }

  func show(_ next: String) async {
    guard next != status || items == nil else { return }
    status = next
    items = nil
    hasMore = false
    await load()
  }

  func load() async {
    let requested = status
    failed = false
    do {
      let result = try await api.alerts(status: requested, page: 1)
      guard requested == status else { return }
      items = result.items
      hasMore = result.has_more
      page = 1
    } catch {
      guard requested == status, !Task.isCancelled else { return }
      failed = true
    }
  }

  func loadMore() async {
    guard hasMore, !loadingMore else { return }
    let requested = status
    let next = page + 1
    loadingMore = true
    defer { loadingMore = false }
    do {
      let result = try await api.alerts(status: requested, page: next)
      guard requested == status, page == next - 1 else { return }
      let known = Set((items ?? []).map(\.code))
      items = (items ?? []) + result.items.filter { !known.contains($0.code) }
      hasMore = result.has_more
      page = next
    } catch {
      if requested == status, !Task.isCancelled {
        self.error = "No pudimos cargar más avisos. Inténtalo de nuevo."
      }
    }
  }

  func release() {
    items?.removeAll { $0.code == held }
    held = nil
  }

  func clearMessages() {
    notice = nil
    error = nil
  }

  /// With `holding`, a resolved notice stays in the list until `release`, while its result shows.
  func resolve(_ review: AlertReview, success: String = "", holding: Bool = false) async -> Outcome {
    guard !saving else { return .failed }
    saving = true
    clearMessages()
    defer { saving = false }
    do {
      let proposal: UUID
      if let attempt, attempt.review == review {
        proposal = attempt.proposal
      } else {
        proposal = try await api.prepare(review)
        attempt = (review, proposal)
      }
      try await api.confirm(proposal)
      attempt = nil
      notice = success.isEmpty ? nil : success
      if review.decision != .edit {
        held = review.code
        if !holding { release() }
      }
      return .done
    } catch APIClient.APIError.conflict {
      attempt = nil
      error = "Este aviso cambió o tiene un posible duplicado. Revísalo de nuevo."
      return .changed
    } catch APIClient.APIError.unauthorized {
      attempt = nil
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
    } catch is URLError {
      error = "No pudimos confirmar el cambio. Puedes reintentar sin duplicarlo."
    } catch {
      attempt = nil
      self.error = "No pudimos guardar el cambio. Revisa los datos del aviso."
    }
    return .failed
  }
}
