import SwiftUI

struct ExpenseScreen: View {
  let model: DashboardModel
  @State private var currency = "DOP"
  @State private var offset = 0
  @State private var selected: Date?
  @State private var categoryFilter: ExpenseCategoryFilter?
  @State private var reference = ExpenseReferenceData()
  @State private var showingRecurring = false
  @State private var showingBudgets = false
  @State private var adding = false
  @State private var notice = TransactionUndo()
  @State private var historicalWeek: HistoricalWeek?
  @Namespace private var detail
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private struct HistoricalWeek {
    let start: Date
    let revision: Int
    let expenses: [Movement]?
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 22) {
        if let data = model.data {
          if let activity = data.monthActivity {
            dashboard(data, activity: activity)
          } else {
            Text("No se pudo calcular el total del mes.")
            expenseList(data.expenses ?? [], title: "Últimos gastos", data: data)
          }
        } else if model.loading {
          ProgressView().frame(maxWidth: .infinity)
        }
        if let error = model.error { Text(error).foregroundStyle(Color.pepperError) }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .foregroundStyle(Color.ink)
    .navigationTitle("Gastos")
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button { adding = true } label: { Image(systemName: "plus") }
          .accessibilityLabel("Registrar gasto").disabled(model.data == nil)
        Button { showingRecurring = true } label: { Image(systemName: "calendar.badge.clock") }
          .accessibilityLabel("Gastos recurrentes")
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      // The API only reverses scheduled deposits and bill payments, so there is no undo here.
      TransactionUndoBanner(undo: notice) {}.padding(.horizontal, 20)
    }
    .hidePotts(showingRecurring || adding)
    .sheet(isPresented: $adding) {
      ExpenseEntrySheet(
        model: model, categories: (reference.categories ?? []).filter(\.acceptsExpenses)
      ) { message, date, code in
        notice.present(message, for: nil)
        show(date, currency: code)
      }
    }
    .sheet(isPresented: $showingRecurring) { RecurringExpenses(model: model) }
    .refreshable { await model.reload() }
    .task(id: model.revision) {
      let next = await model.repository.expenseReferenceData()
      if !Task.isCancelled { reference = next }
    }
  }

  private func dashboard(_ data: Dashboard, activity: [Movement]) -> some View {
    let calendar = ExpenseCalendar()
    let days = calendar.week(offset)
    let first = days[0]
    let last = days[6]
    let historical = first < calendar.startOfMonth
    let loaded = historicalWeek.flatMap { $0.start == first && $0.revision == model.revision ? $0 : nil }
    let monthly = calendar.month(activity)
    let weekly = historical ? loaded?.expenses ?? [] : monthly
    let currencies = Set(monthly.map(\.currency) + weekly.map(\.currency) + data.currencies).sorted()
    let code = currencies.contains(currency) ? currency : currencies.first ?? currency
    let day = selected.flatMap { days.contains($0) ? $0 : nil } ?? last
    let inCurrency = monthly.filter { $0.currency == code }
    let dayItems = weekly.filter { $0.currency == code && $0.day == ProductDraft.day(day) }
    let monthTotal = sum(inCurrency)
    let budgets = reference.budgets?.filter {
      $0.currency == code && $0.starts_on == ProductDraft.day(calendar.startOfMonth)
        && $0.ends_on == ProductDraft.day(calendar.endOfMonth)
    }

    return VStack(alignment: .leading, spacing: 24) {
      HStack {
        Text(LocalDay.text(ProductDraft.day(calendar.today), format: "MMMM yyyy"))
          .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        Spacer()
        if currencies.count > 1 {
          Picker("Moneda", selection: Binding(get: { code }, set: { currency = $0 })) {
            ForEach(currencies, id: \.self) { Text($0).tag($0) }
          }.pickerStyle(.menu)
        }
      }
      ExpenseDayChart(
        days: days, selected: day, today: calendar.today, currency: code,
        expenses: historical && loaded?.expenses == nil ? nil : weekly.filter { $0.currency == code },
        failed: loaded != nil && loaded?.expenses == nil,
        art: ExpenseArt(category: dayItems.max {
          ($0.personal_amount?.value ?? 0) < ($1.personal_amount?.value ?? 0)
        }.flatMap(categoryName)),
        choose: { date in
          selected = date
          categoryFilter = nil
        },
        previous: { moveWeek(by: 1) },
        next: { moveWeek(by: -1) }, canGoForward: offset > 0
      )
      monthlySummary(monthTotal, code: code, budgets: budgets, expenses: inCurrency)
      if let categoryFilter {
        expenseList(inCurrency.filter { categoryFilter.matches($0) }, title: categoryFilter.name + " este mes", data: data)
      } else if !historical || loaded?.expenses != nil {
        expenseList(dayItems, title: day == calendar.today ? "Compras de hoy" : "Compras del " + LocalDay.text(ProductDraft.day(day)), data: data)
      }
      categorySection(inCurrency, total: monthTotal)
    }
    .onChange(of: code) { categoryFilter = nil }
    .task(id: ProductDraft.day(first) + "-\(model.revision)") {
      guard historical else { return }
      let items = try? await model.repository.expenses(from: first, through: last)
      if !Task.isCancelled {
        historicalWeek = HistoricalWeek(start: first, revision: model.revision, expenses: items)
      }
    }
  }

  private func show(_ date: Date, currency code: String) {
    let calendar = ExpenseCalendar.calendar
    let day = calendar.startOfDay(for: date)
    let age = calendar.dateComponents([.day], from: day, to: ExpenseCalendar().today).day ?? 0
    currency = code
    offset = max(0, age / 7)
    selected = day
    categoryFilter = nil
  }

  private func moveWeek(by change: Int) {
    offset = max(0, offset + change)
    selected = nil
    categoryFilter = nil
  }

  private func sum(_ expenses: [Movement]) -> Decimal {
    expenses.reduce(0) { $0 + ($1.personal_amount?.value ?? 0) }
  }

  private func categoryName(_ expense: Movement) -> String? {
    expense.category_id.flatMap { reference.categoryNames?[$0] }
  }

  private func monthlySummary(
    _ total: Decimal, code: String, budgets: [ExpenseBudget]?, expenses: [Movement]
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Gastado este mes").foregroundStyle(Color.welcomeCaption)
          Text(Amount(value: total).text(code)).font(.title.bold()).monospacedDigit()
            .accessibilityIdentifier("expenseMonthTotal")
        }
        Spacer()
        Button {
          showingBudgets = true
        } label: {
          Label("Presupuesto", systemImage: "chart.bar").font(.subheadline.weight(.semibold))
            .padding(.horizontal, 11).frame(minHeight: 44)
            .background(Color.pepperSoft, in: Capsule())
        }.buttonStyle(.plain)
      }
      if let budgets, !budgets.isEmpty {
        let limit = budgets.reduce(0) { $0 + $1.amount.value }
        let categories = Set(budgets.map(\.category_id))
        let spent = sum(expenses.filter { $0.category_id.map(categories.contains) ?? false })
        ProgressView(value: progress(spent, limit: limit)).tint(spent > limit ? Color.pepperGold : Color.pepper)
        Text(spent > limit
          ? "Sobre el presupuesto por " + Amount(value: spent - limit).text(code)
          : "Quedan " + Amount(value: limit - spent).text(code) + " en categorías presupuestadas")
          .font(.footnote).foregroundStyle(Color.welcomeCaption)
      }
    }
    .sheet(isPresented: $showingBudgets) {
      NavigationStack {
        List {
          if let budgets {
            if budgets.isEmpty { Text("Todavía no hay presupuestos para este mes.") }
            ForEach(budgets) { budget in
              let used = sum(expenses.filter { $0.category_id == budget.category_id })
              VStack(alignment: .leading, spacing: 8) {
                Text(reference.categoryNames?[budget.category_id] ?? "Categoría").font(.headline)
                ProgressView(value: progress(used, limit: budget.amount.value)).tint(Color.pepper)
                Text(Amount(value: used).text(code) + " de " + budget.amount.text(code))
                  .font(.subheadline).foregroundStyle(Color.welcomeCaption)
              }.padding(.vertical, 5)
            }
          } else {
            Text("No se pudo consultar el presupuesto.")
          }
        }
        .navigationTitle("Presupuesto del mes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Listo") { showingBudgets = false }
          }
        }
      }.presentationDetents([.medium, .large])
    }
  }

  private func progress(_ used: Decimal, limit: Decimal) -> Double {
    limit > 0 ? min(1, NSDecimalNumber(decimal: used / limit).doubleValue) : 0
  }

  private func categorySection(_ items: [Movement], total: Decimal) -> some View {
    let groups = Dictionary(grouping: items) { expense -> ExpenseCategoryFilter in
      let fallback = expense.category_id == nil ? "Sin categoría" : "Categoría no disponible"
      return ExpenseCategoryFilter(id: expense.category_id, name: categoryName(expense) ?? fallback)
    }
    let totals = groups.map { ExpenseCategoryTotal(category: $0.key, total: sum($0.value)) }
    let sections = totals.sorted {
      if $0.total != $1.total { return $0.total > $1.total }
      return $0.category.name < $1.category.name
    }
    return VStack(alignment: .leading, spacing: 10) {
      if !sections.isEmpty {
        Text("En qué se fue").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
          ForEach(sections, id: \.category) { entry in
            let active = categoryFilter == entry.category
            Button {
              categoryFilter = active ? nil : entry.category
            } label: {
              HStack {
                Text(entry.category.name)
                Spacer(minLength: 4)
                Text(progress(entry.total, limit: total).formatted(.percent.precision(.fractionLength(0))))
                  .monospacedDigit().fixedSize()
              }.font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 44)
                .foregroundStyle(active ? Color.black : Color.ink)
                .background(active ? Color.pepperGold : Color.pepperSoft, in: Capsule())
                .contentShape(Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
          }
        }
      }
    }
  }

  private func expenseList(_ items: [Movement], title: String, data: Dashboard) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        if categoryFilter != nil {
          Button("Quitar filtro") { categoryFilter = nil }.font(.subheadline.bold())
        }
      }.padding(.bottom, 4)
      if items.isEmpty {
        Text("No gastaste nada este día.").foregroundStyle(Color.welcomeCaption).padding(.vertical, 12)
      }
      ForEach(items) { expense in
        let category = categoryName(expense)
        NavigationLink {
          MovementReceipt(expense: expense, category: category, data: data)
            .expenseDetailTransition(id: expense.id, namespace: detail, reduceMotion: reduceMotion)
        } label: {
          HStack(spacing: 10) {
            ExpenseIllustration(art: ExpenseArt(category: category), size: 46)
              .background(Color.pepperChartSurface, in: RoundedRectangle(cornerRadius: 14))
            LedgerRow(item: expense, data: data, personal: true)
          }
          .padding(.vertical, 3)
          .contentShape(Rectangle())
          .expenseTransitionSource(id: expense.id, namespace: detail, reduceMotion: reduceMotion)
        }.buttonStyle(.plain).accessibilityIdentifier("expense-\(expense.id)")
        if expense.id != items.last?.id { Divider() }
      }
    }
  }
}

private struct ExpenseCategoryTotal {
  let category: ExpenseCategoryFilter
  let total: Decimal
}

private struct ExpenseCategoryFilter: Hashable {
  let id: String?
  let name: String

  func matches(_ item: Movement) -> Bool { item.category_id == id }
}

struct ExpenseIllustration: View {
  let art: ExpenseArt
  let size: CGFloat

  var body: some View {
    Image(art.asset).resizable().scaledToFit().frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}
private extension View {
  @ViewBuilder func expenseTransitionSource(
    id: String, namespace: Namespace.ID, reduceMotion: Bool
  ) -> some View {
    if #available(iOS 18.0, *), !reduceMotion {
      matchedTransitionSource(id: id, in: namespace)
    } else {
      self
    }
  }

  @ViewBuilder func expenseDetailTransition(
    id: String, namespace: Namespace.ID, reduceMotion: Bool
  ) -> some View {
    if #available(iOS 18.0, *), !reduceMotion {
      navigationTransition(.zoom(sourceID: id, in: namespace))
    } else {
      self
    }
  }
}
