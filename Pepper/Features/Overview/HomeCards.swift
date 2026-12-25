import SwiftUI

struct HomeIllustration: View {
  let asset: String
  let size: CGFloat

  var body: some View {
    Image(asset).resizable().scaledToFit().frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

struct HomeMovementRow: View {
  let item: Movement
  let data: Dashboard
  var personal = false
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    NavigationLink {
      MovementReceipt(expense: item, category: nil, data: data, personal: personal)
    } label: {
      HStack(spacing: 11) {
        if let symbol {
          Image(systemName: symbol).font(.title3).foregroundStyle(Color.pepper)
            .frame(width: 38, height: 38)
            .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
        } else {
          ConceptIcon(name: item.name, category: item.hint(), size: 38)
        }
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
          : AnyLayout(HStackLayout())
        layout {
          VStack(alignment: .leading, spacing: 2) {
            Text(item.name).rowName()
            Text(subtitle).font(.footnote).foregroundStyle(Color.welcomeCaption)
          }
          Spacer(minLength: 4)
          Text(item.receiptAmount(personal: personal)).monospacedDigit()
            .foregroundStyle(item.kind == "income" ? Color.pepper : Color.ink)
        }
      }
      .frame(minHeight: 48)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("homeMovement-" + item.id)
  }

  private var subtitle: String {
    let date = LocalDay.near(item.occurred_at)
    if item.isThirdPartyMovement { return date + " · Dinero de terceros" }
    let account = data.accounts.first { $0.id == item.account_id && $0.currency == item.currency }
    // The digits stay beside the name of their account when the line breaks.
    let titled = account?.titled.replacingOccurrences(of: " ··", with: "\u{a0}··")
      .replacingOccurrences(of: "·· ", with: "··\u{a0}")
    return [item.place?.name, date, titled].compactMap { $0 }.joined(separator: " · ")
  }

  /// Money that only changes place has a symbol. Purchases and income have a drawing.
  private var symbol: String? {
    if item.isThirdPartyMovement { return "person.2" }
    switch item.kind {
    case "transfer", "exchange": return "arrow.left.arrow.right"
    case "card_payment", "loan_payment": return "creditcard"
    default: return nil
    }
  }
}

extension ScenarioGoals.Goal {
  var fraction: Double {
    guard amount.value > 0 else { return 0 }
    return min(1, max(0, NSDecimalNumber(decimal: saved.value / amount.value).doubleValue))
  }
}

struct HomeGoalDetail: View {
  let goal: ScenarioGoals.Goal
  let repository: DashboardRepository

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(goal.name).font(.title3.bold())
              Text(goal.saved.text(goal.currency)).font(.largeTitle.bold()).monospacedDigit()
              Text("de " + goal.amount.text(goal.currency)).foregroundStyle(Color.welcomeCaption)
            }
            Spacer(minLength: 0)
            ConceptIcon(name: goal.name, category: "ahorro", size: 78)
          }
          ProgressView(value: goal.fraction).tint(Color.pepperGreen)
            .accessibilityLabel("Avance de la meta")
          Text(goal.fraction == 1 ? "Meta cumplida" :
            "Faltan " + Amount(value: goal.amount.value - goal.saved.value).text(goal.currency))
            .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        }.padding(20)
          .background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 26))
        LabeledContent("Fecha objetivo", value: LocalDay.text(goal.deadline, format: "d MMM yyyy"))
        NavigationLink("Ver todas las metas") { GoalsView(repository: repository) }
      }.padding(20)
    }
    .background(Color.pepperHomeSurface).clearsMenu().navigationTitle("Meta").navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .hidePotts()
  }
}

extension DashboardRepository {
  func highlightedGoal(now: Date = .now) async throws -> ScenarioGoals.Goal? {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_HOME_GOALS"] ?? "{\"goals\":[]}"
        let goals = try JSONDecoder().decode(ScenarioGoals.self, from: Data(json.utf8))
        return nextGoal(goals.goals, from: now)
      }
    #endif
    let scenarios: [ScenarioSummary] = try await read("scenarios")
    var goals: [ScenarioGoals.Goal] = []
    var failure: (any Error)?
    var loaded = scenarios.isEmpty
    for scenario in scenarios {
      try Task.checkCancellation()
      do {
        let result: ScenarioGoals = try await read("scenarios/" + scenario.id)
        goals += result.goals
        loaded = true
      } catch {
        failure = error
      }
    }
    if !loaded, let failure { throw failure }
    return nextGoal(goals, from: now)
  }

  private func nextGoal(_ goals: [ScenarioGoals.Goal], from now: Date) -> ScenarioGoals.Goal? {
    let today = ProductDraft.day(now)
    return goals.filter { $0.deadline >= today && $0.saved.value < $0.amount.value }
      .min { $0.deadline < $1.deadline }
  }
}
