import SwiftUI
import Supabase

private struct InvestmentRecord: Decodable, Identifiable {
    let id: UUID
    let assetType: String
    let market: String?
    let symbol: String?
    let name: String
    let currencyCode: String
    let manualPrice: Double?
    let latestPrice: Double?
    let quantity: Double?
    let costBasis: Double?
    let walletName: String?
    enum CodingKeys: String, CodingKey {
        case id, name, symbol
        case assetType = "asset_type"
        case market
        case currencyCode = "currency_code"
        case manualPrice = "manual_price"
        case latestPrice = "latest_price"
        case quantity
        case costBasis = "cost_basis"
        case walletName = "wallet_name"
    }
    var displayPrice: Double? { latestPrice ?? manualPrice }
}

private typealias TWSEStockSuggestion = TaiwanStock

private struct InvestmentPayload: Encodable {
    let user_id: UUID
    let asset_type: String
    let market: String?
    let symbol: String?
    let name: String
    let currency_code: String
    let manual_price: Double?
    let quantity: Double
    let cost_basis: Double
    let wallet_name: String?
}


private struct InvestmentWalletAccount: Decodable, Identifiable {
    let id: UUID
    let name: String
    let balance: Double
    let currencyCode: String
    enum CodingKeys: String, CodingKey {
        case id, name, balance
        case currencyCode = "currency_code"
    }
}
private struct InvestmentTradeRequest: Identifiable {
    let id = UUID()
    let investment: InvestmentRecord
    let tradeType: String
}
private struct RecordInvestmentTradeParams: Encodable {
    let p_investment_id: UUID
    let p_wallet_account_id: UUID
    let p_trade_type: String
    let p_traded_on: String
    let p_quantity: Double
    let p_unit_price: Double
    let p_fees: Double
    let p_tax: Double
    let p_note: String?
}

struct InvestmentsView: View {
    @State private var items: [InvestmentRecord] = []
    @State private var walletAccounts: [InvestmentWalletAccount] = []
    @State private var twseQuotes: [String: Double] = [:]
    @State private var twseStocks: [TWSEStockSuggestion] = []
    @State private var quoteDateLabel: String?
    @State private var tradeRequest: InvestmentTradeRequest?
    @State private var showingAdd = false
    @State private var editingItem: InvestmentRecord?
    @State private var errorMessage: String?
    @State private var isLoading = true
    private let client = SupabaseConfig.client

    private var stockItems: [InvestmentRecord] { items.filter { $0.assetType != "crypto" } }
    private var cryptoItems: [InvestmentRecord] { items.filter { $0.assetType == "crypto" } }
    private func marketLabel(_ type: String) -> String {
        switch type {
        case "listed": return "上市"
        case "otc": return "上櫃"
        case "emerging": return "興櫃"
        case "tw_stock": return "台股"
        case "us_stock": return "美股"
        case "hk_stock": return "港股"
        case "etf": return "ETF"
        case "fund": return "基金"
        case "crypto": return "加密貨幣"
        default: return "其他"
        }
    }

    @ViewBuilder private func investmentRow(_ item: InvestmentRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.headline)
                    Text("\(marketLabel(item.market ?? item.assetType)) · \(item.symbol ?? item.assetType)").font(.caption).foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text((quotePrice(for: item) ?? item.displayPrice).map { formattedPrice($0) } ?? "未設定價格")
                        .font(.headline.monospacedDigit()).foregroundStyle(AppTheme.champagne)
                    Text(item.currencyCode).font(.caption2).foregroundStyle(AppTheme.secondaryText)
                }
            }
            if let averageCost = averageCost(for: item) {
                HStack {
                    Text(item.assetType == "crypto" ? "持有均價" : "每股均價")
                        .font(.caption).foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Text("\(item.currencyCode) \(formattedPrice(averageCost))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(AppTheme.champagne)
                }
            }
            if item.assetType == "crypto", let wallet = item.walletName, !wallet.isEmpty {
                Label(wallet, systemImage: "wallet.bifold").font(.caption).foregroundStyle(AppTheme.secondaryText)
            }
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(item.assetType == "crypto" ? "持有數量" : "持有股數").frame(maxWidth: .infinity, alignment: .leading)
                    Text("投入成本").frame(maxWidth: .infinity, alignment: .center)
                    Text("目前市值").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.caption2.weight(.medium)).foregroundStyle(AppTheme.secondaryText)
                .padding(.horizontal, 10).padding(.vertical, 8)
                Divider().overlay(AppTheme.secondaryText.opacity(0.25))
                HStack(spacing: 6) {
                    Text((item.quantity ?? 0).formatted(.number.grouping(.automatic).precision(.fractionLength(0))))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(item.currencyCode) \(formattedIntegerAmount(item.costBasis ?? 0))")
                        .frame(maxWidth: .infinity, alignment: .center)
                    Text(holdingMarketValue(for: item).map { "\(item.currencyCode) \(formattedIntegerAmount($0))" } ?? "尚無報價")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.72)
                .padding(.horizontal, 10).padding(.vertical, 10)
            }
            .background(AppTheme.background.opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 10) {
                Button { tradeRequest = InvestmentTradeRequest(investment: item, tradeType: "buy") } label: {
                    Label("買入", systemImage: "plus.circle")
                }.buttonStyle(.bordered).tint(AppTheme.profit)
                Button { tradeRequest = InvestmentTradeRequest(investment: item, tradeType: "sell") } label: {
                    Label("賣出", systemImage: "minus.circle")
                }.buttonStyle(.bordered).tint(AppTheme.loss)
                Spacer()
                Text("點擊編輯").font(.caption2).foregroundStyle(AppTheme.secondaryText)
            }.font(.caption)
        }
        .padding(14).background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle()).onTapGesture { editingItem = item }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { Task { await delete(item) } } label: { Label("刪除", systemImage: "trash") }
            Button { editingItem = item } label: { Label("編輯", systemImage: "pencil") }.tint(AppTheme.champagne)
        }
        .contextMenu {
            Button("編輯", systemImage: "pencil") { editingItem = item }
            Button("刪除", systemImage: "trash", role: .destructive) { Task { await delete(item) } }
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    Section { ProgressView("載入投資資料…") }
                } else {
                    Section {
                        if stockItems.isEmpty {
                            ContentUnavailableView("尚無股票／ETF／基金", systemImage: "chart.line.uptrend.xyaxis", description: Text("點選右上角＋新增股票、ETF 或基金。"))
                        } else {
                            ForEach(stockItems) { item in investmentRow(item) }
                        }
                    } header: { Text("股票／ETF／基金") }
                    Section {
                        if cryptoItems.isEmpty {
                            ContentUnavailableView("尚無加密貨幣", systemImage: "bitcoinsign.circle", description: Text("點選右上角＋，選擇「加密貨幣」新增幣種、數量與存放錢包。"))
                        } else {
                            ForEach(cryptoItems) { item in investmentRow(item) }
                        }
                    } header: { Text("加密貨幣") }
                }
                Section {
                    Text(quoteDateLabel.map { "台股上市／上櫃免費收盤行情｜資料日期：\($0)｜非盤中即時報價" }
                         ?? "台股上市／上櫃免費盤後收盤行情；下拉可更新。未取得報價時會沿用手動價格。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                    Text("資料來源：TWSE 上市行情及 TPEx 上櫃行情／上櫃與興櫃公司基本資料 OpenAPI。興櫃行情未接入自動報價時沿用手動價格。")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("投資管理")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(AppTheme.champagne)
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showingAdd) {
                InvestmentEditor(stocks: twseStocks) { id, name, type, symbol, currency, price, quantity, costBasis, walletName in
                    if let id {
                        return await update(id: id, name: name, type: type, symbol: symbol,
                                            currency: currency, price: price, quantity: quantity, costBasis: costBasis, walletName: walletName)
                    }
                    return await add(name: name, type: type, symbol: symbol, currency: currency,
                                     price: price, quantity: quantity, costBasis: costBasis, walletName: walletName)
                }
                .preferredColorScheme(.dark)
            }
            .sheet(item: $editingItem) { item in
                InvestmentEditor(existing: item, stocks: twseStocks) { id, name, type, symbol, currency, price, quantity, costBasis, walletName in
                    guard let id else { return false }
                    return await update(id: id, name: name, type: type, symbol: symbol,
                                        currency: currency, price: price, quantity: quantity, costBasis: costBasis, walletName: walletName)
                }
                .preferredColorScheme(.dark)
            }
            .sheet(item: $tradeRequest) { request in
                InvestmentTradeEditor(request: request, accounts: walletAccounts) { accountID, date, quantity, price, fees, tax, note in
                    await recordTrade(request: request, accountID: accountID, date: date, quantity: quantity, price: price, fees: fees, tax: tax, note: note)
                }.preferredColorScheme(.dark)
            }
            .alert("投資資料", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let rows: [InvestmentRecord] = try await client.from("investments")
                .select("id,asset_type,market,symbol,name,currency_code,manual_price,latest_price,quantity,cost_basis,wallet_name")
                .eq("is_archived", value: false)
                .order("created_at", ascending: false).execute().value
            items = rows
            let accounts: [InvestmentWalletAccount] = try await client.from("wallet_accounts")
                .select("id,name,balance,currency_code").eq("is_active", value: true)
                .order("created_at", ascending: true).execute().value
            walletAccounts = accounts
            await loadTWSEResults()
        } catch is CancellationError {
            // Ignore expected cancellation when SwiftUI ends or replaces a refresh task.
            return
        } catch { errorMessage = "讀取投資資料失敗：\(error.localizedDescription)" }
    }

    private func quotePrice(for item: InvestmentRecord) -> Double? {
        guard item.currencyCode == "TWD",
              let symbol = item.symbol?.trimmingCharacters(in: .whitespacesAndNewlines),
              !symbol.isEmpty else { return nil }
        return twseQuotes[symbol]
    }

    private func holdingMarketValue(for item: InvestmentRecord) -> Double? {
        guard let price = quotePrice(for: item) ?? item.displayPrice else { return nil }
        return max(0, item.quantity ?? 0) * price
    }

    private func averageCost(for item: InvestmentRecord) -> Double? {
        let quantity = item.quantity ?? 0
        guard quantity > 0, let totalCost = item.costBasis, totalCost > 0 else { return nil }
        return totalCost / quantity
    }

    private func formattedPrice(_ value: Double) -> String {
        value.formatted(.number.grouping(.automatic).precision(.fractionLength(0...2)))
    }

    private func formattedIntegerAmount(_ value: Double) -> String {
        value.formatted(.number.grouping(.automatic).precision(.fractionLength(0)))
    }

    @MainActor private func loadTWSEResults() async {
        async let catalog = TaiwanStockService.fetchCatalog()
        async let quotes = TaiwanStockService.fetchQuotes()
        let (stocks, prices) = await (catalog, quotes)
        if !stocks.isEmpty { twseStocks = stocks }
        if !prices.isEmpty {
            twseQuotes = prices
            quoteDateLabel = nil
        }
    }

    private func marketValue(for type: String) -> String? {
        switch type {
        case "tw_stock": return "listed"
        case "tw_otc": return "otc"
        case "tw_emerging": return "emerging"
        default: return nil
        }
    }

    @MainActor private func add(name: String, type: String, symbol: String, currency: String,
                                price: Double?, quantity: Double, costBasis: Double, walletName: String?) async -> Bool {
        do {
            let userID = try await client.auth.session.user.id
            let isTaiwanStock = ["tw_stock", "tw_otc", "tw_emerging"].contains(type)
            let payload = InvestmentPayload(user_id: userID, asset_type: isTaiwanStock ? "tw_stock" : type,
                market: marketValue(for: type), symbol: symbol.isEmpty ? nil : symbol, name: name, currency_code: currency,
                manual_price: price, quantity: quantity, cost_basis: costBasis, wallet_name: walletName)
            try await client.from("investments").insert(payload).execute()
            await load()
            return true
        } catch { errorMessage = "新增投資標的失敗：\(error.localizedDescription)"; return false }
    }

    @MainActor private func update(id: UUID, name: String, type: String, symbol: String,
                                   currency: String, price: Double?, quantity: Double, costBasis: Double, walletName: String?) async -> Bool {
        do {
            let isTaiwanStock = ["tw_stock", "tw_otc", "tw_emerging"].contains(type)
            let payload = InvestmentUpdatePayload(asset_type: isTaiwanStock ? "tw_stock" : type,
                market: marketValue(for: type), symbol: symbol.isEmpty ? nil : symbol,
                name: name, currency_code: currency, manual_price: price, quantity: quantity, cost_basis: costBasis, wallet_name: walletName)
            try await client.from("investments").update(payload).eq("id", value: id.uuidString).execute()
            await load()
            return true
        } catch {
            errorMessage = "修改投資資料失敗：\(error.localizedDescription)"
            return false
        }
    }

    @MainActor private func recordTrade(request: InvestmentTradeRequest, accountID: UUID, date: Date,
                                         quantity: Double, price: Double, fees: Double, tax: Double, note: String) async -> Bool {
        do {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let params = RecordInvestmentTradeParams(
                p_investment_id: request.investment.id, p_wallet_account_id: accountID,
                p_trade_type: request.tradeType, p_traded_on: formatter.string(from: date),
                p_quantity: quantity, p_unit_price: price, p_fees: fees, p_tax: tax,
                p_note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
            )
            try await client.rpc("record_investment_trade", params: params).execute()
            await load()
            return true
        } catch {
            errorMessage = "股票買賣失敗：\(error.localizedDescription)"
            return false
        }
    }

    @MainActor private func delete(_ item: InvestmentRecord) async {
        do {
            try await client.from("investments").delete().eq("id", value: item.id.uuidString).execute()
            await load()
        } catch { errorMessage = "刪除投資標的失敗：\(error.localizedDescription)" }
    }
}

private struct InvestmentUpdatePayload: Encodable {
    let asset_type: String
    let market: String?
    let symbol: String?
    let name: String
    let currency_code: String
    let manual_price: Double?
    let quantity: Double
    let cost_basis: Double
    let wallet_name: String?
}

private struct InvestmentEditor: View {
    let existing: InvestmentRecord?
    let stocks: [TWSEStockSuggestion]
    let onSave: (UUID?, String, String, String, String, Double?, Double, Double, String?) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var type: String
    @State private var symbol: String
    @State private var currency: String
    @State private var price: String
    @State private var quantity: String
    @State private var costBasis: String
    @State private var walletName: String
    @State private var error: String?
    @State private var saving = false

    init(existing: InvestmentRecord? = nil, stocks: [TWSEStockSuggestion] = [],
         onSave: @escaping (UUID?, String, String, String, String, Double?, Double, Double, String?) async -> Bool) {
        self.existing = existing
        self.stocks = stocks
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _type = State(initialValue: existing?.market.map { $0 == "listed" ? "tw_stock" : ($0 == "otc" ? "tw_otc" : "tw_emerging") } ?? existing?.assetType ?? "tw_stock")
        _symbol = State(initialValue: existing?.symbol ?? "")
        _currency = State(initialValue: existing?.currencyCode ?? "TWD")
        _price = State(initialValue: existing?.manualPrice.map { value in String(describing: value) } ?? "")
        _quantity = State(initialValue: existing?.quantity.map { value in String(describing: value) } ?? "0")
        _costBasis = State(initialValue: existing?.costBasis.map { value in String(describing: value) } ?? "0")
        _walletName = State(initialValue: existing?.walletName ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    editorCard(title: "資產類型", subtitle: "先選擇要新增的投資種類") {
                        Picker("類型", selection: $type) {
                            Text("上市").tag("tw_stock")
                            Text("上櫃").tag("tw_otc")
                            Text("興櫃").tag("tw_emerging")
                            Text("美股").tag("us_stock")
                            Text("港股").tag("hk_stock")
                            Text("ETF").tag("etf")
                            Text("加密貨幣").tag("crypto")
                            Text("基金").tag("fund")
                            Text("其他").tag("other")
                        }
                        .pickerStyle(.menu)
                        .tint(AppTheme.champagne)
                        .onChange(of: type) { _, newValue in
                            if newValue == "crypto" && currency == "TWD" { currency = "USD" }
                            if newValue != "crypto" { walletName = "" }
                            if ["tw_stock", "tw_otc", "tw_emerging"].contains(newValue) { currency = "TWD" }
                        }
                    }
                    editorCard(title: type == "crypto" ? "幣種資料" : "投資標的", subtitle: "輸入名稱、代號與價格") {
                        if type == "crypto" {
                            Picker("幣種", selection: $symbol) {
                                Text("Bitcoin（BTC）").tag("BTC")
                                Text("Ethereum（ETH）").tag("ETH")
                                Text("Solana（SOL）").tag("SOL")
                                Text("BNB").tag("BNB")
                                Text("XRP").tag("XRP")
                                Text("USDT").tag("USDT")
                                Text("USDC").tag("USDC")
                                Text("其他／自訂").tag("CUSTOM")
                            }.tint(AppTheme.champagne)
                            if symbol == "CUSTOM" || !["BTC","ETH","SOL","BNB","XRP","USDT","USDC"].contains(symbol) {
                                editorField("自訂幣種代號", placeholder: "例如 ADA", text: $symbol)
                                    .textInputAutocapitalization(.characters)
                            }
                            editorField("幣種名稱", placeholder: "例如 Bitcoin", text: $name)
                        } else {
                            editorField("名稱", placeholder: "例如 台積電", text: $name)
                            editorField("股票代號", placeholder: "例如 2330", text: $symbol)
                            let query = (symbol.isEmpty ? name : symbol).trimmingCharacters(in: .whitespacesAndNewlines)
                            if ["tw_stock", "tw_otc", "tw_emerging"].contains(type), !query.isEmpty {
                                let matches = stocks.filter {
                                    $0.code.localizedCaseInsensitiveContains(query) ||
                                    $0.name.localizedCaseInsensitiveContains(query)
                                }.prefix(8)
                                if !matches.isEmpty {
                                    VStack(spacing: 0) {
                                        ForEach(Array(matches)) { stock in
                                            Button {
                                                name = stock.name
                                                symbol = stock.code
                                                currency = "TWD"
                                                type = stock.assetType
                                            } label: {
                                                HStack {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(stock.name).foregroundStyle(.primary)
                                                        Text(stock.marketName).font(.caption2).foregroundStyle(AppTheme.secondaryText)
                                                    }
                                                    Spacer()
                                                    Text(stock.code).foregroundStyle(AppTheme.secondaryText)
                                                }.padding(.vertical, 8)
                                            }
                                            Divider()
                                        }
                                    }
                                }
                            }
                        }
                        Picker("幣別", selection: $currency) {
                            Text("TWD").tag("TWD")
                            Text("USD").tag("USD")
                            Text("HKD").tag("HKD")
                        }.tint(AppTheme.champagne)
                        editorField("目前單價", placeholder: "選填，手動輸入", text: $price)
                            .keyboardType(.decimalPad)
                    }
                    if type == "crypto" {
                        editorCard(title: "存放錢包", subtitle: "可填交易所或自行保管的錢包名稱") {
                            editorField("錢包／交易所", placeholder: "例如 Binance、MAX、冷錢包", text: $walletName)
                        }
                    }
                    editorCard(title: "持有資料", subtitle: "持有數量與投入成本會固定顯示在持有清單") {
                        editorField(type == "crypto" ? "持有數量" : "持有股數", placeholder: "輸入持有數量", text: $quantity)
                            .keyboardType(.decimalPad)
                        Divider().overlay(AppTheme.secondaryText.opacity(0.2))
                        editorField("投入成本", placeholder: "輸入累計投入金額", text: $costBasis)
                            .keyboardType(.decimalPad)
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(AppTheme.loss).padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.loss.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }.padding(16)
            }
            .background(AppTheme.background)
            .navigationTitle(existing == nil ? "新增投資標的" : "編輯投資標的")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)) }
                        .accessibilityLabel("取消")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }
                        .fontWeight(.semibold).disabled(saving)
                }
            }
        }
        .tint(AppTheme.champagne)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private func editorCard<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(AppTheme.secondaryText)
            }
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func editorField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(AppTheme.secondaryText)
            TextField(placeholder, text: text)
                .padding(.horizontal, 12).padding(.vertical, 11)
                .background(AppTheme.background.opacity(0.9))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    private func submit() async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { error = "請輸入投資標的名稱。"; return }
        let priceValue = price.isEmpty ? nil : Double(price.replacingOccurrences(of: ",", with: ""))
        let quantityValue = Double(quantity.replacingOccurrences(of: ",", with: ""))
        let costValue = Double(costBasis.replacingOccurrences(of: ",", with: ""))
        guard (price.isEmpty || (priceValue != nil && priceValue! >= 0)),
              let quantityValue, quantityValue >= 0,
              let costValue, costValue >= 0 else {
            error = "價格、股數或投入成本格式不正確。"
            return
        }
        saving = true
        let ok = await onSave(existing?.id, cleanName, type,
            symbol.trimmingCharacters(in: .whitespacesAndNewlines), currency,
            priceValue, quantityValue, costValue,
            walletName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : walletName.trimmingCharacters(in: .whitespacesAndNewlines))
        saving = false
        if ok { dismiss() }
    }
}

private struct InvestmentTradeEditor: View {
    let request: InvestmentTradeRequest
    let accounts: [InvestmentWalletAccount]
    let onSave: (UUID, Date, Double, Double, Double, Double, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID?
    @State private var date = Date()
    @State private var quantity = ""
    @State private var price = ""
    @State private var fees = "0"
    @State private var tax = "0"
    @State private var note = ""
    @State private var saving = false
    @State private var error: String?

    private var matchingAccounts: [InvestmentWalletAccount] {
        accounts.filter { $0.currencyCode == request.investment.currencyCode }
    }
    init(request: InvestmentTradeRequest, accounts: [InvestmentWalletAccount],
         onSave: @escaping (UUID, Date, Double, Double, Double, Double, String) async -> Bool) {
        self.request = request
        self.accounts = accounts
        self.onSave = onSave
        _accountID = State(initialValue: accounts.first(where: { $0.currencyCode == request.investment.currencyCode })?.id)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(request.tradeType == "buy" ? "買入股票" : "賣出股票") {
                    LabeledContent("投資標的", value: request.investment.name)
                    LabeledContent("幣別", value: request.investment.currencyCode)
                    if request.tradeType == "sell" {
                        LabeledContent("目前持有股數", value: (request.investment.quantity ?? 0).formatted(.number.grouping(.automatic).precision(.fractionLength(0))))
                    }
                }
                Section(request.tradeType == "buy" ? "扣款帳戶" : "收款帳戶") {
                    if matchingAccounts.isEmpty {
                        Text("沒有相同幣別的錢包帳戶。請先到「錢包」新增 \(request.investment.currencyCode) 帳戶。")
                            .foregroundStyle(AppTheme.loss)
                    } else {
                        Picker("選擇帳戶", selection: $accountID) {
                            ForEach(matchingAccounts) { account in
                                Text("\(account.name)（\(account.currencyCode) \(account.balance.formatted(.number.precision(.fractionLength(0...2))))）")
                                    .tag(Optional(account.id))
                            }
                        }
                    }
                }
                Section("成交資料") {
                    TextField("股數", text: $quantity).keyboardType(.decimalPad)
                    TextField("每股成交價", text: $price).keyboardType(.decimalPad)
                    TextField("手續費", text: $fees).keyboardType(.decimalPad)
                    TextField("交易稅", text: $tax).keyboardType(.decimalPad)
                    DatePicker("交易日期", selection: $date, displayedComponents: .date)
                    TextField("備註（選填）", text: $note, axis: .vertical).lineLimit(2...4)
                }
                if let error { Section { Text(error).foregroundStyle(AppTheme.loss) } }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle(request.tradeType == "buy" ? "股票買入" : "股票賣出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }.accessibilityLabel("返回") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "處理中…" : "確認") { Task { await submit() } }
                        .disabled(saving || matchingAccounts.isEmpty || accountID == nil)
                }
            }
        }.tint(AppTheme.champagne)
    }
    private func submit() async {
        func number(_ value: String) -> Double? { Double(value.replacingOccurrences(of: ",", with: "")) }
        guard let q = number(quantity), q > 0, let p = number(price), p >= 0,
              let f = number(fees), f >= 0, let t = number(tax), t >= 0 else {
            error = "請確認股數、成交價、手續費及交易稅皆為有效數字。"
            return
        }
        if request.tradeType == "sell" && q > (request.investment.quantity ?? 0) {
            error = "賣出股數不可超過目前持有股數。"
            return
        }
        guard let accountID else { error = "請選擇錢包帳戶。"; return }
        saving = true
        let ok = await onSave(accountID, date, q, p, f, t, note)
        saving = false
        if ok { dismiss() }
    }
}

private struct CreditCardRecord: Decodable, Identifiable {
    let id: UUID
    let bankName: String
    let cardName: String
    let lastFour: String?
    let closingDay: Int?
    let dueDay: Int?
    let creditLimit: Double
    let creditUsedAmount: Double
    let sortOrder: Int
    var availableCredit: Double { creditLimit - creditUsedAmount }
    var usageRatio: Double { creditLimit > 0 ? min(max(creditUsedAmount / creditLimit, 0), 1) : 0 }
    enum CodingKeys: String, CodingKey {
        case id
        case bankName = "bank_name"
        case cardName = "card_name"
        case lastFour = "last_four"
        case closingDay = "closing_day"
        case dueDay = "due_day"
        case creditLimit = "credit_limit"
        case creditUsedAmount = "credit_used_amount"
        case sortOrder = "sort_order"
    }
}

private struct CreditCardPayload: Encodable {
    let user_id: UUID
    let bank_name: String
    let card_name: String
    let last_four: String?
    let closing_day: Int?
    let due_day: Int?
    let credit_limit: Double
    let credit_used_amount: Double
    let sort_order: Int
}

private struct CardChargeRow: Decodable {
    let creditCardID: UUID
    let amount: Double
    enum CodingKeys: String, CodingKey {
        case creditCardID = "credit_card_id"
        case amount
    }
}

private struct CardPaymentRow: Decodable {
    let creditCardID: UUID
    let amount: Double
    enum CodingKeys: String, CodingKey {
        case creditCardID = "credit_card_id"
        case amount
    }
}

private struct CardWalletAccount: Decodable, Identifiable {
    let id: UUID
    let name: String
    let balance: Double
    let currencyCode: String
    enum CodingKeys: String, CodingKey {
        case id, name, balance
        case currencyCode = "currency_code"
    }
}

private struct CardPurchaseParams: Encodable {
    let p_credit_card_id: UUID
    let p_occurred_on: String
    let p_name: String
    let p_total_amount: Double
    let p_note: String?
}

private struct CardPaymentParams: Encodable {
    let p_credit_card_id: UUID
    let p_wallet_account_id: UUID
    let p_paid_on: String
    let p_amount: Double
    let p_note: String?
}

private enum CreditCardSheet: Identifiable {
    case edit(CreditCardRecord?)
    case purchase(CreditCardRecord)
    case payment(CreditCardRecord)

    var id: String {
        switch self {
        case .edit(let card): return "edit-\(card?.id.uuidString ?? "new")"
        case .purchase(let card): return "purchase-\(card.id.uuidString)"
        case .payment(let card): return "payment-\(card.id.uuidString)"
        }
    }
}

struct CreditCardsView: View {
    @State private var cards: [CreditCardRecord] = []
    @State private var charges: [CardChargeRow] = []
    @State private var payments: [CardPaymentRow] = []
    @State private var walletAccounts: [CardWalletAccount] = []
    @State private var activeSheet: CreditCardSheet?
    @State private var isLoading = true
    @State private var errorMessage: String?
    private let client = SupabaseConfig.client

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("載入信用卡…")
                } else if cards.isEmpty {
                    ContentUnavailableView("尚無信用卡", systemImage: "creditcard",
                        description: Text("點選右上角＋，新增銀行、卡片及帳單日期。"))
                } else {
                    ForEach(cards) { card in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(card.cardName).font(.headline)
                                    Text(card.bankName).font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                                }
                                Spacer()
                                Text(card.lastFour.map { "•••• \($0)" } ?? "未填卡號")
                                    .font(.caption).foregroundStyle(AppTheme.champagne)
                            }
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text("信用額度").font(.caption).foregroundStyle(AppTheme.secondaryText)
                                    Spacer()
                                    Text(money(card.creditLimit)).font(.subheadline.weight(.semibold).monospacedDigit())
                                }
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("已使用額度").font(.caption).foregroundStyle(AppTheme.secondaryText)
                                        Text(money(currentUsedAmount(for: card))).font(.subheadline.weight(.semibold).monospacedDigit())
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("剩餘可用額度").font(.caption).foregroundStyle(AppTheme.secondaryText)
                                        Text(money(card.availableCredit))
                                            .font(.title3.weight(.bold).monospacedDigit())
                                            .foregroundStyle(card.availableCredit < 0 ? AppTheme.loss : AppTheme.profit)
                                    }
                                }
                                if card.creditLimit > 0 {
                                    ProgressView(value: card.usageRatio)
                                        .tint(card.usageRatio >= 0.9 ? AppTheme.loss : AppTheme.champagne)
                                    Text("額度使用率 \((card.usageRatio * 100).formatted(.number.precision(.fractionLength(0))))%")
                                        .font(.caption2).foregroundStyle(AppTheme.secondaryText)
                                }
                            }
                            .padding(11)
                            .background(AppTheme.background.opacity(0.72))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("目前未繳").font(.caption).foregroundStyle(AppTheme.secondaryText)
                                    Text(money(debt(for: card)))
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(debt(for: card) > 0 ? AppTheme.loss : AppTheme.profit)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(card.closingDay.map { "結帳日 \(String($0)) 日" } ?? "未設定結帳日")
                                    Text(card.dueDay.map { "繳款日 \(String($0)) 日" } ?? "未設定繳款日")
                                }
                                .font(.caption).foregroundStyle(AppTheme.secondaryText)
                            }
                            HStack(spacing: 8) {
                                Button { activeSheet = .purchase(card) } label: {
                                    Label("新增消費", systemImage: "plus.circle")
                                }.buttonStyle(.bordered).tint(AppTheme.champagne)
                                Button { activeSheet = .payment(card) } label: {
                                    Label("繳款", systemImage: "banknote")
                                }.buttonStyle(.bordered).tint(AppTheme.profit)
                                Spacer()
                                Button { activeSheet = .edit(card) } label: {
                                    Image(systemName: "pencil")
                                }.buttonStyle(.bordered).tint(.secondary)
                            }
                            .font(.caption)
                        }
                        .padding(.vertical, 7)
                        .contextMenu {
                            Button("編輯", systemImage: "pencil") { activeSheet = .edit(card) }
                            Button("停用信用卡", systemImage: "archive", role: .destructive) {
                                Task { await archive(card) }
                            }
                        }
                        .moveDisabled(false)
                    }
                    .onMove(perform: moveCards)
                }
                Section {
                    Text("按右上角「編輯」可拖曳調整信用卡顯示順序。此排序不會改動額度或消費紀錄。新增消費會同步增加已使用額度與目前未繳；繳款會扣除所選銀行／現金帳戶餘額，並同步降低已使用額度與目前未繳。")
                        .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("信用卡管理")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { activeSheet = .edit(nil) } label: {
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(AppTheme.champagne)
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .edit(let card):
                    CreditCardEditor(card: card) { id, bank, name, lastFour, closing, due, limit, used in
                        await saveCard(id: id, bank: bank, name: name, lastFour: lastFour, closing: closing, due: due, limit: limit, used: used)
                    }.preferredColorScheme(.dark)
                case .purchase(let card):
                    CardPurchaseEditor(card: card) { name, amount, date, note in
                        await recordPurchase(card: card, name: name, amount: amount, date: date, note: note)
                    }.preferredColorScheme(.dark)
                case .payment(let card):
                    CardPaymentEditor(card: card, accounts: walletAccounts) { accountID, amount, date, note in
                        await recordPayment(card: card, accountID: accountID, amount: amount, date: date, note: note)
                    }.preferredColorScheme(.dark)
                }
            }
            .alert("信用卡資料", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
        .tint(AppTheme.champagne)
    }

    // credit_used_amount is the single source of truth for current unpaid usage.
    private func currentUsedAmount(for card: CreditCardRecord) -> Double {
        max(0, card.creditUsedAmount)
    }

    private func debt(for card: CreditCardRecord) -> Double {
        currentUsedAmount(for: card)
    }

    private func money(_ value: Double) -> String {
        value.formatted(.currency(code: "TWD").precision(.fractionLength(0)))
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let cardRows: [CreditCardRecord] = client.from("credit_cards")
                .select("id,bank_name,card_name,last_four,closing_day,due_day,credit_limit,credit_used_amount,sort_order")
                .eq("is_active", value: true).order("sort_order", ascending: true).order("created_at", ascending: false).execute().value
            async let chargeRows: [CardChargeRow] = client.from("transaction_splits")
                .select("credit_card_id,amount").eq("payment_method", value: "credit_card").execute().value
            async let paymentRows: [CardPaymentRow] = client.from("card_payments")
                .select("credit_card_id,amount").execute().value
            async let accountRows: [CardWalletAccount] = client.from("wallet_accounts")
                .select("id,name,balance,currency_code").eq("is_active", value: true)
                .order("created_at", ascending: true).execute().value
            let (c, ch, p, a) = try await (cardRows, chargeRows, paymentRows, accountRows)
            cards = c
            charges = ch
            payments = p
            walletAccounts = a
        } catch is CancellationError {
            // Ignore expected cancellation when SwiftUI ends or replaces a refresh task.
            return
        } catch {
            errorMessage = "讀取信用卡失敗：\(error.localizedDescription)"
        }
    }

    @MainActor private func saveCard(id: UUID?, bank: String, name: String, lastFour: String, closing: Int?, due: Int?, limit: Double, used: Double) async -> Bool {
        do {
            let userID = try await client.auth.session.user.id
            let existingOrder = cards.first(where: { $0.id == id })?.sortOrder
            let nextOrder = (cards.map { $0.sortOrder }.max() ?? -1) + 1
            let payload = CreditCardPayload(user_id: userID, bank_name: bank, card_name: name,
                last_four: lastFour.isEmpty ? nil : lastFour, closing_day: closing, due_day: due, credit_limit: limit, credit_used_amount: used, sort_order: existingOrder ?? nextOrder)
            if let id {
                try await client.from("credit_cards").update(payload).eq("id", value: id.uuidString).execute()
            } else {
                try await client.from("credit_cards").insert(payload).execute()
            }
            await load()
            return true
        } catch {
            errorMessage = "儲存信用卡失敗：\(error.localizedDescription)"
            return false
        }
    }

    private func moveCards(from source: IndexSet, to destination: Int) {
        cards.move(fromOffsets: source, toOffset: destination)
        Task { await persistCardOrder() }
    }

    @MainActor private func persistCardOrder() async {
        do {
            for (index, card) in cards.enumerated() {
                struct OrderPayload: Encodable { let sort_order: Int }
                try await client.from("credit_cards")
                    .update(OrderPayload(sort_order: index))
                    .eq("id", value: card.id.uuidString)
                    .execute()
            }
            await load()
        } catch {
            errorMessage = "儲存信用卡順序失敗：\\(error.localizedDescription)"
            await load()
        }
    }

    @MainActor private func archive(_ card: CreditCardRecord) async {
        do {
            try await client.from("credit_cards").update(["is_active": false]).eq("id", value: card.id.uuidString).execute()
            await load()
        } catch { errorMessage = "停用信用卡失敗：\(error.localizedDescription)" }
    }

    @MainActor private func recordPurchase(card: CreditCardRecord, name: String, amount: Double, date: Date, note: String) async -> Bool {
        do {
            let params = CardPurchaseParams(p_credit_card_id: card.id, p_occurred_on: Self.dateString(date),
                p_name: name, p_total_amount: amount, p_note: note.isEmpty ? nil : note)
            try await client.rpc("record_credit_card_purchase", params: params).execute()
            await load()
            return true
        } catch {
            errorMessage = "新增信用卡消費失敗：\(error.localizedDescription)"
            return false
        }
    }

    @MainActor private func recordPayment(card: CreditCardRecord, accountID: UUID, amount: Double, date: Date, note: String) async -> Bool {
        do {
            let params = CardPaymentParams(p_credit_card_id: card.id, p_wallet_account_id: accountID,
                p_paid_on: Self.dateString(date), p_amount: amount, p_note: note.isEmpty ? nil : note)
            try await client.rpc("record_credit_card_payment", params: params).execute()
            await load()
            return true
        } catch {
            errorMessage = "信用卡繳款失敗：\(error.localizedDescription)"
            return false
        }
    }

    private static func dateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

private struct CreditCardEditor: View {
    let card: CreditCardRecord?
    let onSave: (UUID?, String, String, String, Int?, Int?, Double, Double) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var bank: String
    @State private var name: String
    @State private var lastFour: String
    @State private var closing: String
    @State private var due: String
    @State private var creditLimit: String
    @State private var creditUsedAmount: String
    @State private var creditRemainingAmount: String
    @State private var amountEntryMode = "used"
    @State private var error: String?
    @State private var saving = false

    init(card: CreditCardRecord?, onSave: @escaping (UUID?, String, String, String, Int?, Int?, Double, Double) async -> Bool) {
        self.card = card
        self.onSave = onSave
        _bank = State(initialValue: card?.bankName ?? "")
        _name = State(initialValue: card?.cardName ?? "")
        _lastFour = State(initialValue: card?.lastFour ?? "")
        _closing = State(initialValue: card?.closingDay.map(String.init) ?? "")
        _due = State(initialValue: card?.dueDay.map(String.init) ?? "")
        let limit = card?.creditLimit ?? 0
        let used = card?.creditUsedAmount ?? 0
        _creditLimit = State(initialValue: card.map { String($0.creditLimit) } ?? "")
        _creditUsedAmount = State(initialValue: card.map { String($0.creditUsedAmount) } ?? "")
        _creditRemainingAmount = State(initialValue: String(max(0, limit - used)))
    }

    private var parsedCreditLimit: Double {
        Double(creditLimit.replacingOccurrences(of: ",", with: "")) ?? 0
    }
    private var parsedUsedAmount: Double {
        Double(creditUsedAmount.replacingOccurrences(of: ",", with: "")) ?? 0
    }
    private var parsedRemainingAmount: Double {
        Double(creditRemainingAmount.replacingOccurrences(of: ",", with: "")) ?? 0
    }
    private var calculatedRemainingText: String {
        max(0, parsedCreditLimit - parsedUsedAmount).formatted(.number.grouping(.automatic).precision(.fractionLength(0...2)))
    }
    private var calculatedUsedText: String {
        max(0, parsedCreditLimit - parsedRemainingAmount).formatted(.number.grouping(.automatic).precision(.fractionLength(0...2)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("信用卡資料") {
                    TextField("銀行名稱", text: $bank)
                    TextField("卡片名稱", text: $name)
                    TextField("卡號末四碼（選填）", text: $lastFour).keyboardType(.numberPad)
                        .onChange(of: lastFour) { _, value in lastFour = String(value.filter(\.isNumber).prefix(4)) }
                    TextField("結帳日（1–31，選填）", text: $closing).keyboardType(.numberPad)
                    TextField("繳款日（1–31，選填）", text: $due).keyboardType(.numberPad)
                }
                Section("信用卡額度設定") {
                    TextField("信用卡總額度（新台幣）", text: $creditLimit).keyboardType(.decimalPad)
                    Picker("輸入方式", selection: $amountEntryMode) {
                        Text("輸入已使用額度").tag("used")
                        Text("輸入剩餘可用額度").tag("remaining")
                    }
                    .pickerStyle(.segmented)
                    if amountEntryMode == "used" {
                        TextField("已使用額度（新台幣）", text: $creditUsedAmount).keyboardType(.decimalPad)
                        LabeledContent("自動計算剩餘可用額度", value: calculatedRemainingText)
                    } else {
                        TextField("剩餘可用額度（新台幣）", text: $creditRemainingAmount).keyboardType(.decimalPad)
                        LabeledContent("自動計算已使用額度", value: calculatedUsedText)
                    }
                    Text("可選擇輸入已使用或剩餘可用額度，另一項會依總額度自動計算。新增消費與繳款仍會同步更新已使用額度及目前未繳。")
                        .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                }
                Text("只需輸入末四碼，請勿輸入完整卡號或安全碼。")
                    .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle(card == nil ? "新增信用卡" : "編輯信用卡").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }.accessibilityLabel("返回") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }.disabled(saving)
                }
            }
        }.tint(AppTheme.champagne)
    }

    private func submit() async {
        let b = bank.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !b.isEmpty && !n.isEmpty else { error = "請輸入銀行及卡片名稱。"; return }
        guard lastFour.isEmpty || lastFour.count == 4 else { error = "末四碼請輸入 4 位數字。"; return }
        let c = closing.isEmpty ? nil : Int(closing)
        let d = due.isEmpty ? nil : Int(due)
        guard (closing.isEmpty || (c != nil && (1...31).contains(c!))),
              (due.isEmpty || (d != nil && (1...31).contains(d!))) else {
            error = "結帳日及繳款日請輸入 1 到 31。"; return
        }
        let limitValue = creditLimit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : Double(creditLimit.replacingOccurrences(of: ",", with: ""))
        let enteredValue: Double?
        if amountEntryMode == "used" {
            enteredValue = creditUsedAmount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : parsedUsedAmount
        } else {
            enteredValue = creditRemainingAmount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : parsedRemainingAmount
        }
        guard let limitValue, let enteredValue, limitValue >= 0, enteredValue >= 0 else {
            error = "信用額度及已使用／剩餘額度請輸入 0 或正數。"; return
        }
        guard enteredValue <= limitValue else {
            error = amountEntryMode == "used" ? "已使用額度不可大於信用卡總額度。" : "剩餘可用額度不可大於信用卡總額度。"
            return
        }
        let usedValue = amountEntryMode == "used" ? enteredValue : limitValue - enteredValue
        saving = true
        let ok = await onSave(card?.id, b, n, lastFour, c, d, limitValue, usedValue)
        saving = false
        if ok { dismiss() }
    }
}

private struct CardPurchaseEditor: View {
    let card: CreditCardRecord
    let onSave: (String, Double, Date, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section("消費卡片") { LabeledContent("信用卡", value: "\(card.bankName) \(card.cardName)") }
                Section("消費資料") {
                    TextField("消費項目（例如：超市、餐廳）", text: $name)
                    TextField("金額（新台幣）", text: $amount).keyboardType(.decimalPad)
                    DatePicker("消費日期", selection: $date, displayedComponents: .date)
                    TextField("備註（選填）", text: $note, axis: .vertical).lineLimit(2...4)
                }
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("新增信用卡消費").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }.accessibilityLabel("返回") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }.disabled(saving)
                }
            }
        }.tint(AppTheme.champagne)
    }

    private func submit() async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { error = "請輸入消費項目。"; return }
        guard let value = Double(amount.replacingOccurrences(of: ",", with: "")), value > 0 else {
            error = "請輸入大於 0 的有效金額。"; return
        }
        saving = true
        let ok = await onSave(clean, value, date, note.trimmingCharacters(in: .whitespacesAndNewlines))
        saving = false
        if ok { dismiss() }
    }
}

private struct CardPaymentEditor: View {
    let card: CreditCardRecord
    let accounts: [CardWalletAccount]
    let onSave: (UUID, Double, Date, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID?
    @State private var amount = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var error: String?
    @State private var saving = false

    private var twdAccounts: [CardWalletAccount] { accounts.filter { $0.currencyCode == "TWD" } }

    var body: some View {
        NavigationStack {
            Form {
                Section("繳款信用卡") { LabeledContent("信用卡", value: "\(card.bankName) \(card.cardName)") }
                Section("繳款資料") {
                    if twdAccounts.isEmpty {
                        Text("請先到「更多」→「錢包管理」新增 TWD 銀行或現金帳戶。")
                            .foregroundStyle(AppTheme.loss)
                    } else {
                        Picker("扣款帳戶", selection: $accountID) {
                            ForEach(twdAccounts) { account in
                                Text("\(account.name)（餘額 \(account.balance.formatted(.number.precision(.fractionLength(0...2))))）")
                                    .tag(Optional(account.id))
                            }
                        }
                    }
                    TextField("繳款金額（新台幣）", text: $amount).keyboardType(.decimalPad)
                    DatePicker("繳款日期", selection: $date, displayedComponents: .date)
                    TextField("備註（選填）", text: $note, axis: .vertical).lineLimit(2...4)
                }
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("信用卡繳款").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }.accessibilityLabel("返回") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }
                        .disabled(saving || twdAccounts.isEmpty || accountID == nil)
                }
            }
            .onAppear { if accountID == nil { accountID = twdAccounts.first?.id } }
        }.tint(AppTheme.champagne)
    }

    private func submit() async {
        guard let id = accountID, twdAccounts.contains(where: { $0.id == id }) else {
            error = "請選擇 TWD 扣款帳戶。"; return
        }
        guard let value = Double(amount.replacingOccurrences(of: ",", with: "")), value > 0 else {
            error = "請輸入大於 0 的有效金額。"; return
        }
        saving = true
        let ok = await onSave(id, value, date, note.trimmingCharacters(in: .whitespacesAndNewlines))
        saving = false
        if ok { dismiss() }
    }
}
