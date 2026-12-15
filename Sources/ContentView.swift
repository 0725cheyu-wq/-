import SwiftUI
import Supabase
import Charts

enum NavigationFeature: String, CaseIterable, Identifiable {
    case transactions, investments, creditCards, wallet
    var id: String { rawValue }
    var title: String {
        switch self {
        case .transactions: return "收支"
        case .investments: return "投資"
        case .creditCards: return "信用卡"
        case .wallet: return "錢包"
        }
    }
    var symbol: String {
        switch self {
        case .transactions: return "list.bullet.rectangle"
        case .investments: return "chart.line.uptrend.xyaxis"
        case .creditCards: return "creditcard"
        case .wallet: return "wallet.bifold"
        }
    }
    static let defaultOrder = allCases
    static func decodeOrder(_ raw: String) -> [NavigationFeature] {
        let saved = raw.split(separator: ",").compactMap { NavigationFeature(rawValue: String($0)) }
        return saved + allCases.filter { !saved.contains($0) }
    }
    static func decodeEnabled(_ raw: String) -> Set<NavigationFeature> {
        Set(raw.split(separator: ",").compactMap { NavigationFeature(rawValue: String($0)) })
    }
}

struct ContentView: View {
    let onSignOut: () -> Void
    @AppStorage("navigation.enabledFeatures") private var enabledRaw = "transactions,investments,creditCards,wallet"
    @AppStorage("navigation.featureOrder") private var orderRaw = "transactions,investments,creditCards,wallet"
    @AppStorage("data.refreshToken") private var dataRefreshToken = 0
    init(onSignOut: @escaping () -> Void = {}) { self.onSignOut = onSignOut }
    private var visibleFeatures: [NavigationFeature] {
        let enabled = NavigationFeature.decodeEnabled(enabledRaw)
        return NavigationFeature.decodeOrder(orderRaw).filter { enabled.contains($0) }
    }
    // iOS 的 TabView 超過五個項目會自動建立系統 More 清單。
    // 投資保留在「更多」管理頁，不放到底部 TabView，避免出現第二層 More。
    private var tabFeatures: [NavigationFeature] {
        visibleFeatures.filter { $0 != .investments }
    }
    @State private var selectedTab = "overview"

    var body: some View {
        TabView(selection: $selectedTab) {
            OverviewView(onNavigate: navigateTo).tabItem { Label("總覽", systemImage: "square.grid.2x2") }.tag("overview")
            ForEach(tabFeatures) { feature in
                switch feature {
                case .transactions: TransactionsView().tabItem { Label(feature.title, systemImage: feature.symbol) }.tag(feature.rawValue)
                case .investments: InvestmentsView().tabItem { Label(feature.title, systemImage: feature.symbol) }.tag(feature.rawValue)
                case .creditCards: CreditCardsView().tabItem { Label(feature.title, systemImage: feature.symbol) }.tag(feature.rawValue)
                case .wallet: WalletView().tabItem { Label(feature.title, systemImage: feature.symbol) }.tag(feature.rawValue)
                }
            }
            ManagementView(onSignOut: onSignOut).tabItem { Label("More", systemImage: "ellipsis.circle") }.tag("management")
        }
        .id(dataRefreshToken)
        .tint(AppTheme.champagne)
    }

    private func navigateTo(_ feature: NavigationFeature) {
        if tabFeatures.contains(feature) {
            selectedTab = feature.rawValue
        } else {
            selectedTab = "management"
        }
    }
}

struct ManagementView: View {
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    InvestmentsView()
                } label: {
                    Label("投資管理", systemImage: "chart.line.uptrend.xyaxis")
                }
                NavigationLink {
                    WalletView()
                } label: {
                    Label("錢包管理", systemImage: "wallet.bifold")
                }
                NavigationLink {
                    InsuranceView()
                } label: {
                    Label("保險管理", systemImage: "shield")
                }
                NavigationLink {
                    NotificationsView()
                } label: {
                    Label("通知中心", systemImage: "envelope")
                }
                NavigationLink {
                    ReportsView()
                } label: {
                    Label("年／月報表與 PDF 備份", systemImage: "chart.bar.doc.horizontal")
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

private struct OverviewWalletAccount: Decodable {
    let balance: Double
    let currencyCode: String
    enum CodingKeys: String, CodingKey {
        case balance
        case currencyCode = "currency_code"
    }
}

private struct OverviewInvestment: Decodable {
    let assetType: String
    let symbol: String?
    let currencyCode: String
    let quantity: Double?
    let manualPrice: Double?
    let latestPrice: Double?
    let costBasis: Double?
    enum CodingKeys: String, CodingKey {
        case quantity, symbol
        case assetType = "asset_type"
        case currencyCode = "currency_code"
        case manualPrice = "manual_price"
        case latestPrice = "latest_price"
        case costBasis = "cost_basis"
    }
    var marketValue: Double { max(0, quantity ?? 0) * (latestPrice ?? manualPrice ?? 0) }
}
private struct OverviewTWSEQuote: Decodable {
    let Code: String
    let ClosingPrice: String
    var price: Double? {
        Double(ClosingPrice.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct AssetValueHistoryPoint: Decodable, Identifiable {
    let id: UUID
    let asOfDate: String
    let marketValue: Double
    let investedAmount: Double
    enum CodingKeys: String, CodingKey {
        case id
        case asOfDate = "as_of_date"
        case marketValue = "market_value"
        case investedAmount = "invested_amount"
    }
    var date: Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: asOfDate) ?? .now
    }
}

private struct AssetValueHistoryPayload: Encodable {
    let user_id: UUID
    let as_of_date: String
    let market_value: Double
    let invested_amount: Double
}

private struct OverviewCardAmount: Decodable {
    let amount: Double
}

private struct OverviewView: View {
    let onNavigate: (NavigationFeature) -> Void
    @State private var rows: [OverviewTransaction] = []
    @State private var walletAccounts: [OverviewWalletAccount] = []
    @State private var investments: [OverviewInvestment] = []
    @State private var twseQuotes: [String: Double] = [:]
    @State private var assetHistory: [AssetValueHistoryPoint] = []
    @State private var showAssetHistory = false
    @State private var cardCharges: [OverviewCardAmount] = []
    @State private var cardPayments: [OverviewCardAmount] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showInsuranceSheet = false
    @State private var showNotificationsSheet = false
    @State private var showForeignCurrencySheet = false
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

    private var twdCash: Double {
        walletAccounts.filter { $0.currencyCode == "TWD" }.reduce(0) { $0 + $1.balance }
    }
    private var twdInvestments: Double {
        investments.filter { $0.currencyCode == "TWD" && $0.assetType != "crypto" }.reduce(0) { $0 + marketValue(for: $1) }
    }
    private var twdCrypto: Double {
        investments.filter { $0.currencyCode == "TWD" && $0.assetType == "crypto" }.reduce(0) { $0 + marketValue(for: $1) }
    }
    private func marketValue(for item: OverviewInvestment) -> Double {
        let symbol = item.symbol?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let quote = item.currencyCode == "TWD" ? twseQuotes[symbol] : nil
        return max(0, item.quantity ?? 0) * (quote ?? item.latestPrice ?? item.manualPrice ?? 0)
    }
    private var cardDebt: Double {
        max(0, cardCharges.reduce(0) { $0 + $1.amount } - cardPayments.reduce(0) { $0 + $1.amount })
    }
    private var netWorth: Double { twdCash + twdInvestments + twdCrypto - cardDebt }
    // 總投入＝股票／ETF 投入成本＋台幣現金與銀行餘額－信用卡未繳款
    private var totalInvested: Double {
        let stockCost = investments
            .filter { $0.currencyCode == "TWD" && $0.assetType != "crypto" }
            .reduce(0) { $0 + ($1.costBasis ?? 0) }
        return stockCost + twdCash - cardDebt
    }
    private var investmentMarketValue: Double {
        investments.filter { $0.currencyCode == "TWD" }.reduce(0) { $0 + marketValue(for: $1) }
    }
    private var hasForeignCurrency: Bool {
        walletAccounts.contains { $0.currencyCode != "TWD" } || investments.contains { $0.currencyCode != "TWD" }
    }

    private var foreignCurrencySummary: String {
        let foreign = walletAccounts.filter { $0.currencyCode != "TWD" }
        return foreign.isEmpty ? "尚未設定" : "\(foreign.count) 個外幣帳戶"
    }

    private var monthTitle: String {
        Date.now.formatted(.dateTime.year().month(.wide))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Button { showAssetHistory = true } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text("總資產").font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                                Text("市值").font(.caption2).foregroundStyle(AppTheme.champagne)
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.secondaryText)
                            }
                            Text(money(netWorth))
                                .font(.system(size: 27, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                            HStack {
                                Text("台幣現金＋投資市值－信用卡未繳金額")
                                    .font(.caption2).foregroundStyle(AppTheme.secondaryText)
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("總投入").font(.caption2).foregroundStyle(AppTheme.secondaryText)
                                    Text(money(totalInvested)).font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.champagne)
                                }
                            }
                        }
                        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                    }.buttonStyle(.plain).accessibilityLabel("總資產與投入金額，點擊查看資產趨勢")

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
                        Button { onNavigate(.transactions) } label: {
                            monthlyCard(title: "本月收入", amount: income, color: AppTheme.profit, symbol: "arrow.down.left")
                        }.buttonStyle(.plain)
                        Button { onNavigate(.transactions) } label: {
                            monthlyCard(title: "本月支出", amount: expense, color: AppTheme.loss, symbol: "arrow.up.right")
                        }.buttonStyle(.plain)
                    }

                    VStack(spacing: 14) {
                        SummaryRow(title: "本月結餘", value: money(income - expense),
                                   color: income >= expense ? AppTheme.profit : AppTheme.loss)
                        Button { onNavigate(.transactions) } label: {
                            SummaryRow(title: "本月紀錄", value: "\(rows.count) 筆", color: .white)
                        }.buttonStyle(.plain)
                    }
                    .padding(18)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))

                    Text("資產分類")
                        .font(.headline)
                        .foregroundStyle(AppTheme.champagne)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        if showCash { AssetSummaryCard(title: "現金／銀行", symbol: "banknote", value: money(twdCash), detail: "僅統計 TWD 帳戶") { onNavigate(.wallet) } }
                        if showInvestments { AssetSummaryCard(title: "股票及 ETF", symbol: "chart.line.uptrend.xyaxis", value: money(twdInvestments), detail: "依持有數量及目前價格估算") { onNavigate(.investments) } }
                        if showCrypto { AssetSummaryCard(title: "加密貨幣", symbol: "bitcoinsign.circle", value: money(twdCrypto), detail: "依持有數量及目前價格估算") { onNavigate(.investments) } }
                        if showInsurance { AssetSummaryCard(title: "保險", symbol: "shield", value: "保單管理", detail: "保費、扣款週期及到期提醒") { showInsuranceSheet = true } }
                        if showOtherAssets { AssetSummaryCard(title: "其他資產／外幣", symbol: "banknote", value: foreignCurrencySummary, detail: "查看及管理各銀行外幣餘額") { showForeignCurrencySheet = true } }
                        if showCreditCardDebt { AssetSummaryCard(title: "信用卡負債", symbol: "creditcard", value: money(cardDebt), detail: "消費總額扣除已繳款") { onNavigate(.creditCards) } }
                    }

                    if hasForeignCurrency {
                        Text("注意：外幣帳戶及外幣投資尚未換算為台幣，因此不列入淨資產總額。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    if isLoading {
                        ProgressView("正在更新財務資料…")
                            .tint(AppTheme.champagne)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("財務總覽")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNotificationsSheet = true } label: {
                        Image(systemName: "envelope").font(.title3).foregroundStyle(AppTheme.champagne)
                    }.accessibilityLabel("通知中心")
                }
            }
            .sheet(isPresented: $showInsuranceSheet) { InsuranceView().preferredColorScheme(.dark) }
            .sheet(isPresented: $showForeignCurrencySheet) { WalletView(foreignOnly: true).preferredColorScheme(.dark) }
            .sheet(isPresented: $showNotificationsSheet) { NotificationsView().preferredColorScheme(.dark) }
            .sheet(isPresented: $showAssetHistory) {
                AssetHistoryView(points: assetHistory, currentMarketValue: investmentMarketValue, currentInvested: totalInvested)
                    .preferredColorScheme(.dark)
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .refreshable { await loadMonth(); await ReminderScheduler.refresh(client: client) }
            .task {
                await loadMonth()
                await ReminderScheduler.refresh(client: client)
            }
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
            async let monthRows: [OverviewTransaction] = client.from("transactions")
                .select("kind,total_amount,occurred_on")
                .eq("user_id", value: userID.uuidString)
                .gte("occurred_on", value: formatter.string(from: start))
                .lt("occurred_on", value: formatter.string(from: nextMonth))
                .execute().value
            async let cashRows: [OverviewWalletAccount] = client.from("wallet_accounts")
                .select("balance,currency_code").eq("is_active", value: true).execute().value
            async let investmentRows: [OverviewInvestment] = client.from("investments")
                .select("asset_type,symbol,currency_code,quantity,manual_price,latest_price,cost_basis")
                .eq("is_archived", value: false)
                .eq("user_id", value: userID.uuidString)
                .execute().value
            async let chargeRows: [OverviewCardAmount] = client.from("transaction_splits")
                .select("amount").eq("payment_method", value: "credit_card").execute().value
            async let paymentRows: [OverviewCardAmount] = client.from("card_payments")
                .select("amount").execute().value
            let (m, c, i, ch, p) = try await (monthRows, cashRows, investmentRows, chargeRows, paymentRows)
            await loadTWSEQuotes()
            rows = m
            walletAccounts = c
            investments = i
            cardCharges = ch
            cardPayments = p
            await refreshAssetHistory(userID: userID, investments: i)
        } catch is CancellationError {
            // Ignore expected cancellation when SwiftUI ends or replaces a refresh task.
            return
        } catch {
            errorMessage = "讀取財務總覽失敗：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func loadTWSEQuotes() async {
        guard let url = URL(string: "https://openapi.twse.com.tw/v1/exchangeReport/STOCK_DAY_ALL") else { return }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
            let rows = try JSONDecoder().decode([OverviewTWSEQuote].self, from: data)
            var prices: [String: Double] = [:]
            for row in rows {
                let code = row.Code.trimmingCharacters(in: .whitespacesAndNewlines)
                if let price = row.price, price > 0, !code.isEmpty { prices[code] = price }
            }
            if !prices.isEmpty { twseQuotes = prices }
        } catch {
            // Keep saved latest/manual prices if the public quote feed is unavailable.
        }
    }

    private func refreshAssetHistory(userID: UUID, investments: [OverviewInvestment]) async {
        let portfolio = investments.filter { $0.currencyCode == "TWD" }
        let market = portfolio.reduce(0) { $0 + marketValue(for: $1) }
        let stockCost = portfolio
            .filter { $0.assetType != "crypto" }
            .reduce(0) { $0 + ($1.costBasis ?? 0) }
        let invested = stockCost + twdCash - cardDebt
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        let payload = AssetValueHistoryPayload(user_id: userID, as_of_date: formatter.string(from: .now), market_value: market, invested_amount: invested)
        do {
            try await client.from("asset_value_history").upsert(payload, onConflict: "user_id,as_of_date").execute()
            assetHistory = try await client.from("asset_value_history")
                .select("id,as_of_date,market_value,invested_amount")
                .eq("user_id", value: userID.uuidString)
                .order("as_of_date", ascending: true)
                .execute().value
        } catch {
            // History is supplemental; keep the live overview available if it cannot be saved.
        }
    }
}

private struct AssetHistoryView: View {
    let points: [AssetValueHistoryPoint]
    let currentMarketValue: Double
    let currentInvested: Double
    @Environment(\.dismiss) private var dismiss
    private func money(_ value: Double) -> String {
        value.formatted(.currency(code: "TWD").precision(.fractionLength(0)))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("市值").font(.caption).foregroundStyle(AppTheme.secondaryText)
                            Text(money(currentMarketValue)).font(.headline).foregroundStyle(AppTheme.profit)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text("總投入").font(.caption).foregroundStyle(AppTheme.secondaryText)
                            Text(money(currentInvested)).font(.headline).foregroundStyle(AppTheme.champagne)
                        }
                    }
                    Chart {
                        ForEach(points) { point in
                            LineMark(x: .value("日期", point.date), y: .value("總投入", point.investedAmount), series: .value("類別", "總投入"))
                                .foregroundStyle(AppTheme.champagne).lineStyle(StrokeStyle(lineWidth: 2.5))
                            LineMark(x: .value("日期", point.date), y: .value("市值", point.marketValue), series: .value("類別", "市值"))
                                .foregroundStyle(AppTheme.profit).lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }
                    .frame(height: 260)
                    .chartLegend(position: .bottom, alignment: .center)
                    .chartYAxis { AxisMarks(position: .leading) }
                    if points.count < 2 {
                        Text("資產趨勢會從今天開始累積。每天開啟 App 時會更新一次紀錄；目前尚無足夠的歷史資料形成折線。")
                            .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .padding(20)
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("資產趨勢")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.foregroundStyle(AppTheme.champagne) } }
        }
    }
}

private struct AssetSummaryCard: View {
    let title: String
    let symbol: String
    let value: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
        VStack(alignment: .leading, spacing: 9) {
            Image(systemName: symbol).font(.title3).foregroundStyle(AppTheme.champagne)
            Text(title).font(.subheadline).foregroundStyle(.white)
            Text(value).font(.headline.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.caption2).foregroundStyle(AppTheme.secondaryText).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
        .padding(16)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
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

// Asset history chart and daily snapshot support.
