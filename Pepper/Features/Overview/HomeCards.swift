import SwiftUI

struct HomeIllustration: View {
  let asset: String
  let size: CGFloat

  var body: some View {
    Image(asset).resizable().scaledToFit().frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

struct HomeExpenseLine: Shape {
  let values: [Decimal]

  func path(in rect: CGRect) -> Path {
    guard values.count > 1 else { return Path() }
    let peak = max(values.max() ?? 0, 1)
    let points = values.enumerated().map { index, value in
      let x = rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1)
      let y = rect.maxY - 2 - (rect.height - 4) * NSDecimalNumber(decimal: value / peak).doubleValue
      return CGPoint(x: x, y: y)
    }
    return Path { path in
      guard let first = points.first else { return }
      path.move(to: first)
      for (start, end) in zip(points, points.dropFirst()) {
        let middle = (start.x + end.x) / 2
        path.addCurve(to: end, control1: CGPoint(x: middle, y: start.y),
          control2: CGPoint(x: middle, y: end.y))
      }
    }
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
      HStack(spacing: 10) {
        Image(systemName: symbol).font(.title3.weight(.semibold))
          .foregroundStyle(Color.pepper)
          .frame(width: 44, height: 44)
          .background(Color.pepperChartSurface, in: RoundedRectangle(cornerRadius: 14))
          .accessibilityHidden(true)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
          : AnyLayout(HStackLayout())
        layout {
          VStack(alignment: .leading, spacing: 3) {
            Text(item.description).fontWeight(.semibold)
            Text(subtitle).font(.footnote).foregroundStyle(Color.welcomeCaption)
          }
          Spacer(minLength: 4)
          Text(item.receiptAmount(personal: personal)).font(.subheadline.bold()).monospacedDigit()
            .foregroundStyle(item.kind == "income" ? Color.pepper : Color.ink)
        }
      }
      .frame(minHeight: 55)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("homeMovement-" + item.id)
  }

  private var subtitle: String {
    let date = LocalDay.text(item.occurred_at)
    if item.isThirdPartyMovement { return date + " · Dinero de terceros" }
    let account = data.accounts.first { $0.id == item.account_id && $0.currency == item.currency }
    return [date, account?.name].compactMap { $0 }.joined(separator: " · ")
  }

  private var symbol: String {
    if item.isThirdPartyMovement { return "person.2" }
    switch item.kind {
    case "income": return "arrow.down.left"
    case "transfer", "exchange": return "arrow.left.arrow.right"
    case "card_payment", "loan_payment": return "creditcard"
    default: return "receipt"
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
            HomeIllustration(asset: "PepperHome-suitcase", size: 78)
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
    .navigationTitle("Meta").navigationBarTitleDisplayMode(.inline)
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
