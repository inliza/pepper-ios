import SwiftUI

struct ExpenseDayChart: View {
  let days: [Date]
  let selected: Date
  let today: Date
  let currency: String
  let expenses: [Movement]?
  let failed: Bool
  /// The largest purchase of the day and its category.
  let top: (name: String, category: String?)?
  let choose: (Date) -> Void
  let previous: () -> Void
  let next: () -> Void
  let canGoForward: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let byDay = Dictionary(grouping: expenses ?? [], by: \.day)
    let totals = days.map { date in
      (byDay[ProductDraft.day(date)] ?? []).reduce(Decimal.zero) { $0 + ($1.personal_amount?.value ?? 0) }
    }
    let peak = totals.max() ?? 0
    let index = days.firstIndex(of: selected) ?? 6
    let count = byDay[ProductDraft.day(selected)]?.count ?? 0
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(selected == today ? "Hoy" : LocalDay.text(ProductDraft.day(selected), format: "EEEE d"))
            .font(.subheadline).foregroundStyle(Color.welcomeCaption)
          if expenses != nil {
            Text(Amount(value: totals[index]).text(currency))
              .font(.largeTitle.bold()).monospacedDigit()
              .contentTransition(.numericText())
              .accessibilityIdentifier("expenseChartTotal")
            Text(count == 0 ? "Día sin gastos" : count == 1 ? "1 compra" : "\(count) compras")
              .font(.subheadline).foregroundStyle(Color.welcomeCaption)
          } else if failed {
            Text("No se pudo cargar esta semana.").font(.subheadline)
          } else {
            ProgressView().accessibilityLabel("Cargando gastos")
          }
        }
        Spacer(minLength: 0)
        ConceptIcon(name: top?.name ?? "dinero", category: top?.category, size: 78, plain: true)
          .contentTransition(.opacity)
      }
      GeometryReader { geometry in
        let width = geometry.size.width / CGFloat(days.count)
        let bars = HStack(spacing: 0) {
          ForEach(days.indices, id: \.self) { i in
            let day = days[i]
            let key = ProductDraft.day(day)
            let amount = totals[i]
            let height = peak > 0 ? 84 * sqrt(NSDecimalNumber(decimal: amount / peak).doubleValue) : 0
            Button { select(day) } label: {
              VStack(spacing: 4) {
                Spacer(minLength: 0)
                Capsule().fill(i == index ? Color.pepper : Color.pepperChartBar)
                  .frame(width: min(24, width * 0.65), height: max(5, height))
                Text(LocalDay.text(key, format: "EEEEE"))
                  .font(.caption).foregroundStyle(Color.welcomeCaption)
                Text(LocalDay.text(key, format: "d"))
                  .font(.subheadline)
                  .frame(width: 28, height: 28)
                  .foregroundStyle(i == index ? Color.black : Color.ink)
                  .background(i == index ? Color.pepperGold : Color.clear, in: Circle())
              }
              .padding(.bottom, 4)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .contentShape(Rectangle())
            }.buttonStyle(.plain)
              .accessibilityLabel(LocalDay.text(key, format: "EEEE d MMMM"))
              .accessibilityValue(expenses == nil ? "Importe no disponible" : Amount(value: amount).text(currency))
              .accessibilityAddTraits(i == index ? .isSelected : [])
              .accessibilityIdentifier("expenseDay-" + key)
          }
        }
        .background(alignment: .leading) {
          RoundedRectangle(cornerRadius: 21).fill(Color.pepperCardPaper)
            .frame(width: width - 3)
            .offset(x: width * CGFloat(index) + 1.5)
        }
        .contentShape(Rectangle())

        if #available(iOS 18.0, *) {
          bars.gesture(ExpenseChartPan { x in scrub(x, width: width) })
        } else {
          bars.simultaneousGesture(
            DragGesture(minimumDistance: 12).onChanged { value in
              guard abs(value.translation.width) > abs(value.translation.height) else { return }
              scrub(value.location.x, width: width)
            }
          )
        }
      }
      .frame(height: 154)
      HStack {
        weekButton("Semana anterior", symbol: "chevron.left", action: previous)
        Spacer(minLength: 4)
        Text(rangeLabel).font(.footnote).foregroundStyle(Color.welcomeCaption).multilineTextAlignment(.center)
        Spacer(minLength: 4)
        weekButton("Semana siguiente", symbol: "chevron.right", action: next)
          .disabled(!canGoForward)
          .opacity(canGoForward ? 1 : 0.35)
      }
    }
    .padding(16)
    .background(Color.pepperChartSurface, in: RoundedRectangle(cornerRadius: 30))
  }

  private var rangeLabel: String {
    let start = ProductDraft.day(days[0]), end = ProductDraft.day(days[6])
    let format = start.prefix(7) == end.prefix(7) ? "d" : "d MMM"
    return LocalDay.text(start, format: format) + " al " + LocalDay.text(end, format: "d 'de' MMMM")
  }

  private func scrub(_ x: CGFloat, width: CGFloat) {
    guard width > 0 else { return }
    let target = min(days.count - 1, max(0, Int(x / width)))
    if days[target] != selected { select(days[target]) }
  }

  private func select(_ date: Date) {
    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.76)) {
      choose(date)
    }
  }

  private func weekButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.subheadline.bold()).frame(width: 44, height: 44)
        .background(Color.pepperCardPaper, in: Circle())
    }.buttonStyle(.plain).accessibilityLabel(label)
  }
}

@available(iOS 18.0, *)
private struct ExpenseChartPan: UIGestureRecognizerRepresentable {
  let move: (CGFloat) -> Void

  final class Direction: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
      let velocity = pan.velocity(in: pan.view)
      return abs(velocity.x) > abs(velocity.y)
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
      other.view is UIScrollView
    }
  }

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Direction { Direction() }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let pan = UIPanGestureRecognizer()
    pan.maximumNumberOfTouches = 1
    pan.delegate = context.coordinator
    return pan
  }

  func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
    if recognizer.state == .began || recognizer.state == .changed || recognizer.state == .ended {
      move(context.converter.localLocation.x)
    }
  }
}
