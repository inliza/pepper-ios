import SwiftUI

/// Which account takes part in a movement: the account on its own card, with room for its name.
struct AccountPicker: View {
  let label: String
  let accounts: [Wallet]
  let data: Dashboard?
  /// The key of the chosen account, or empty.
  @Binding var selection: String

  private var chosen: Wallet? { accounts.first { $0.key == selection } }

  var body: some View {
    Menu {
      Picker(label, selection: $selection) {
        ForEach(accounts, id: \.key) { Text(option($0)).tag($0.key) }
      }
    } label: {
      HStack(spacing: 11) {
        if let chosen {
          LetterTile(text: chosen.badge)
        } else {
          OptionSymbol(symbol: "creditcard").frame(width: 38, height: 38)
            .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 13))
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(label).font(.footnote).foregroundStyle(Color.welcomeCaption)
          Text(chosen?.titled ?? "Elige una cuenta").rowName()
            .foregroundStyle(chosen == nil ? Color.pepper : Color.ink)
          if let chosen {
            Text(detail(chosen)).font(.footnote).foregroundStyle(Color.welcomeCaption)
              .monospacedDigit()
          }
        }.multilineTextAlignment(.leading)
        Spacer(minLength: 4)
        Image(systemName: "chevron.up.chevron.down").font(.footnote)
          .foregroundStyle(Color.welcomeCaption)
      }
      .frame(minHeight: 48).pepperCard().contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label + ", " + (chosen.map(option) ?? "Elige una cuenta"))
    .padding(.vertical, 6)
  }

  private func option(_ account: Wallet) -> String {
    let name = data?.label(account) ?? account.name
    return Set(accounts.map(\.currency)).count > 1 ? name + " · " + account.currency : name
  }

  private func detail(_ account: Wallet) -> String {
    let bank = data?.bank(of: account)
    return [bank == account.name ? nil : bank, account.amountLabel].compactMap { $0 }
      .joined(separator: " · ")
  }
}
