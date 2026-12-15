import SwiftUI
import Supabase

struct ContentView: View {
    let onSignOut: () -> Void

    init(onSignOut: @escaping () -> Void = {}) {
        self.onSignOut = onSignOut
    }

    var body: some View {
        TabView {
            OverviewView()
                .tabItem { Label("總覽", systemImage: "square.grid.2x2") }

            TransactionsView()
                .tabItem { Label("收支", systemImage: "list.bullet.rectangle") }

            InvestmentsView()
                .tabItem { Label("投資", systemImage: "chart.line.uptrend.xyaxis") }

            CreditCardsView()
                .tabItem { Label("信用卡", systemImage: "creditcard") }

            MoreView(onSignOut: onSignOut)
                .tabItem { Label("更多", systemImage: "ellipsis.circle") }
        }
        .tint(AppTheme.champagne)
    }
}

struct MoreView: View {
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    WalletView()
                } label: {
                    Label("錢包管理", systemImage: "wallet.bifold")
                }
                NavigationLink {
                    SettingsView(onSignOut: onSignOut)
                } label: {
                    Label("主頁顯示設定與帳號", systemImage: "slider.horizontal.3")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("更多")
        }
    }
}

private struct OverviewTransaction: Decodable {
    let kind: String
    let totalAmount: Double
    let occurredOn: String

    enum CodingKeys: String, CodingKey {
        case kind
        case totalAmount = "total_amount"
        case occurredOn = "occurred_on"
    }
}

private struct OverviewView: View {
    @State private var rows: [OverviewTransaction] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @AppStorage("overview.showCash") private var showCash = true
    @AppStorage("overview.showInvestments") private var showInvestments = true
    @AppStorage("overview.showCrypto") private var showCrypto = true
    @AppStorage("overview.showInsurance") private var showInsurance = true
    @AppStorage("overview.showOtherAssets") private var showOtherAssets = true
    @AppStorage("overview.showCreditCardDebt") private var showCreditCardDebt = true
    private let client = SupabaseConfig.client

    private var income: Double {
        rows.filter { $0.kind == "income" }.reduce(0) { $0 + $1.totalAmount }
    }

    private var expense: Double {
        rows.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.totalAmount }
    }

    private var monthTitle: String {
        Date.now.formatted(.dateTime.year().month(.wide))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("總資產")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text("尚未建立資產資料")
                            .font(.system(size: 25, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("完成現金、投資與信用卡資料設定後，這裡就能統計淨資產。")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))

                    HStack {
                        Text("本月收支")
                            .font(.headline)
                            .foregroundStyle(AppTheme.champagne)
                        Spacer()
                        Text(monthTitle)
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    HStack(spacing: 10) {
                        monthlyCard(title: "本月收入", amount: income, color: AppTheme.profit, symbol: "arrow.down.left")
                        monthlyCard(title: "本月支出", amount: expense, color: AppTheme.loss, symbol: "arrow.up.right")
                    }

                    VStack(spacing: 14) {
                        SummaryRow(title: "本月結餘", value: money(income - expense),
                                   color: income >= expense ? AppTheme.profit : AppTheme.loss)
                        SummaryRow(title: "本月紀錄", value: "\(rows.count) 筆", color: .white)
                    }
                    .padding(18)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))

                    Text("資產分類")
                        .font(.headline)
                        .foregroundStyle(AppTheme.champagne)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        if showCash { AssetSummaryCard(title: "現金", symbol: "banknote") }
                        if showInvestments { AssetSummaryCard(title: "股票及 ETF", symbol: "chart.line.uptrend.xyaxis") }
                        if showCrypto { AssetSummaryCard(title: "加密貨幣", symbol: "bitcoinsign.circle") }
                        if showInsurance { AssetSummaryCard(title: "保險", symbol: "shield") }
                        if showOtherAssets { AssetSummaryCard(title: "其他資產", symbol: "square.stack.3d.up") }
                        if showCreditCardDebt { AssetSummaryCard(title: "信用卡負債", symbol: "creditcard", isLiability: true) }
                    }

                    if isLoading {
                        ProgressView("正在更新本月收支…")
                            .tint(AppTheme.champagne)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("財務總覽")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .refreshable { await loadMonth() }
            .task { await loadMonth() }
            .alert("總覽資料", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func monthlyCard(title: String, amount: Double, color: Color, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.subheadline)
                .foregroundStyle(color)
            Text(money(amount))
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func money(_ amount: Double) -> String {
        amount.formatted(.currency(code: "TWD").precision(.fractionLength(0)))
    }

    @MainActor
    private func loadMonth() async {
        isLoading = true
        defer { isLoading = false }
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: .now)) ?? .now
        guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: start) else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        do {
            let userID = try await client.auth.session.user.id
            let result: [OverviewTransaction] = try await client
                .from("transactions")
                .select("kind,total_amount,occurred_on")
                .eq("user_id", value: userID.uuidString)
                .gte("occurred_on", value: formatter.string(from: start))
                .lt("occurred_on", value: formatter.string(from: nextMonth))
                .execute()
                .value
            rows = result
        } catch {
            errorMessage = "讀取本月收支失敗：\(error.localizedDescription)"
        }
    }
}

private struct AssetSummaryCard: View {
    let title: String
    let symbol: String
    var isLiability = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isLiability ? AppTheme.loss : AppTheme.champagne)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
            Text("尚未建立資料")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
        .padding(16)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct SummaryRow: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        HStack {
            Text(title).foregroundStyle(AppTheme.secondaryText)
            Spacer()
            Text(value).foregroundStyle(color).fontWeight(.medium)
        }
    }
}

private struct PlaceholderTabView: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 42))
                    .foregroundStyle(AppTheme.champagne)
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(.horizontal, 28)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle(title)
        }
    }
}

#Preview {
    ContentView()
}
