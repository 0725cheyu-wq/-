import SwiftUI
import Supabase

private struct InvestmentRecord: Decodable, Identifiable {
    let id: UUID
    let assetType: String
    let symbol: String?
    let name: String
    let currencyCode: String
    let manualPrice: Double?
    let latestPrice: Double?
    let quantity: Double?
    let costBasis: Double?
    enum CodingKeys: String, CodingKey {
        case id, name, symbol
        case assetType = "asset_type"
        case currencyCode = "currency_code"
        case manualPrice = "manual_price"
        case latestPrice = "latest_price"
        case quantity
        case costBasis = "cost_basis"
    }
    var displayPrice: Double? { latestPrice ?? manualPrice }
}

private struct InvestmentPayload: Encodable {
    let user_id: UUID
    let asset_type: String
    let symbol: String?
    let name: String
    let currency_code: String
    let manual_price: Double?
    let quantity: Double
    let cost_basis: Double
}

struct InvestmentsView: View {
    @State private var items: [InvestmentRecord] = []
    @State private var showingAdd = false
    @State private var editingItem: InvestmentRecord?
    @State private var errorMessage: String?
    @State private var isLoading = true
    private let client = SupabaseConfig.client

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isLoading {
                        ProgressView("載入投資資料…")
                    } else if items.isEmpty {
                        ContentUnavailableView("尚無投資資料", systemImage: "chart.line.uptrend.xyaxis",
                                               description: Text("點選右上角＋，新增股票、ETF、基金或加密貨幣。"))
                    } else {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(item.name).font(.headline)
                                    Spacer()
                                    Text(item.displayPrice.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "未設定價格")
                                        .foregroundStyle(AppTheme.champagne)
                                }
                                HStack {
                                    Text(item.symbol ?? item.assetType)
                                    Spacer()
                                    Text(item.currencyCode).foregroundStyle(AppTheme.secondaryText)
                                }
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                            .onTapGesture { editingItem = item }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    Task { await delete(item) }
                                } label: {
                                    Label("刪除", systemImage: "trash")
                                }
                                Button {
                                    editingItem = item
                                } label: {
                                    Label("編輯", systemImage: "pencil")
                                }
                                .tint(AppTheme.champagne)
                            }
                            .contextMenu {
                                Button("編輯", systemImage: "pencil") { editingItem = item }
                                Button("刪除", systemImage: "trash", role: .destructive) {
                                    Task { await delete(item) }
                                }
                            }
                        }
                    }
                } header: { Text("我的投資標的") }
                Section {
                    Text("目前以手動輸入價格記錄；尚未連接即時報價。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("投資管理")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(AppTheme.champagne)
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showingAdd) {
                InvestmentEditor { id, name, type, symbol, currency, price, quantity, costBasis in
                    if let id {
                        return await update(id: id, name: name, type: type, symbol: symbol,
                                            currency: currency, price: price, quantity: quantity, costBasis: costBasis)
                    }
                    return await add(name: name, type: type, symbol: symbol, currency: currency,
                                     price: price, quantity: quantity, costBasis: costBasis)
                }
                .preferredColorScheme(.dark)
            }
            .sheet(item: $editingItem) { item in
                InvestmentEditor(existing: item) { id, name, type, symbol, currency, price, quantity, costBasis in
                    guard let id else { return false }
                    return await update(id: id, name: name, type: type, symbol: symbol,
                                        currency: currency, price: price, quantity: quantity, costBasis: costBasis)
                }
                .preferredColorScheme(.dark)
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
                .select("id,asset_type,symbol,name,currency_code,manual_price,latest_price,quantity,cost_basis")
                .eq("is_archived", value: false)
                .order("created_at", ascending: false).execute().value
            items = rows
        } catch { errorMessage = "讀取投資資料失敗：\(error.localizedDescription)" }
    }

    @MainActor private func add(name: String, type: String, symbol: String, currency: String,
                                price: Double?, quantity: Double, costBasis: Double) async -> Bool {
        do {
            let userID = try await client.auth.session.user.id
            let payload = InvestmentPayload(user_id: userID, asset_type: type,
                symbol: symbol.isEmpty ? nil : symbol, name: name, currency_code: currency,
                manual_price: price, quantity: quantity, cost_basis: costBasis)
            try await client.from("investments").insert(payload).execute()
            await load()
            return true
        } catch { errorMessage = "新增投資標的失敗：\(error.localizedDescription)"; return false }
    }

    @MainActor private func update(id: UUID, name: String, type: String, symbol: String,
                                   currency: String, price: Double?, quantity: Double, costBasis: Double) async -> Bool {
        do {
            let payload = InvestmentUpdatePayload(asset_type: type, symbol: symbol.isEmpty ? nil : symbol,
                name: name, currency_code: currency, manual_price: price, quantity: quantity, cost_basis: costBasis)
            try await client.from("investments").update(payload).eq("id", value: id.uuidString).execute()
            await load()
            return true
        } catch {
            errorMessage = "修改投資資料失敗：\\(error.localizedDescription)"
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
    let symbol: String?
    let name: String
    let currency_code: String
    let manual_price: Double?
    let quantity: Double
    let cost_basis: Double
}

private struct InvestmentEditor: View {
    let existing: InvestmentRecord?
    let onSave: (UUID?, String, String, String, String, Double?, Double, Double) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var type: String
    @State private var symbol: String
    @State private var currency: String
    @State private var price: String
    @State private var quantity: String
    @State private var costBasis: String
    @State private var error: String?
    @State private var saving = false

    init(existing: InvestmentRecord? = nil,
         onSave: @escaping (UUID?, String, String, String, String, Double?, Double, Double) async -> Bool) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _type = State(initialValue: existing?.assetType ?? "tw_stock")
        _symbol = State(initialValue: existing?.symbol ?? "")
        _currency = State(initialValue: existing?.currencyCode ?? "TWD")
        _price = State(initialValue: existing?.manualPrice.map { value in String(describing: value) } ?? "")
        _quantity = State(initialValue: existing?.quantity.map { value in String(describing: value) } ?? "0")
        _costBasis = State(initialValue: existing?.costBasis.map { value in String(describing: value) } ?? "0")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("投資標的") {
                    TextField("名稱（例如：台積電）", text: $name)
                    Picker("類型", selection: $type) {
                        Text("台股").tag("tw_stock")
                        Text("美股").tag("us_stock")
                        Text("港股").tag("hk_stock")
                        Text("ETF").tag("etf")
                        Text("加密貨幣").tag("crypto")
                        Text("基金").tag("fund")
                        Text("其他").tag("other")
                    }
                    TextField("代號（選填）", text: $symbol)
                    Picker("幣別", selection: $currency) {
                        Text("TWD").tag("TWD"); Text("USD").tag("USD"); Text("HKD").tag("HKD")
                    }
                    TextField("手動價格（選填）", text: $price).keyboardType(.decimalPad)
                }
                Section("持有資料（手動調整不影響錢包）") {
                    TextField("持有股數", text: $quantity).keyboardType(.decimalPad)
                    TextField("投入成本", text: $costBasis).keyboardType(.decimalPad)
                }
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle(existing == nil ? "新增投資標的" : "編輯投資標的")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }.disabled(saving)
                }
            }
        }.tint(AppTheme.champagne)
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
            priceValue, quantityValue, costValue)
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
    enum CodingKeys: String, CodingKey {
        case id
        case bankName = "bank_name"
        case cardName = "card_name"
        case lastFour = "last_four"
        case closingDay = "closing_day"
        case dueDay = "due_day"
    }
}

private struct CreditCardPayload: Encodable {
    let user_id: UUID
    let bank_name: String
    let card_name: String
    let last_four: String?
    let closing_day: Int?
    let due_day: Int?
}

struct CreditCardsView: View {
    @State private var cards: [CreditCardRecord] = []
    @State private var showingAdd = false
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
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(card.cardName).font(.headline)
                                Spacer()
                                Text(card.lastFour.map { "•••• \($0)" } ?? "未填卡號")
                                    .foregroundStyle(AppTheme.champagne)
                            }
                            Text(card.bankName).font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                            HStack {
                                Text(card.closingDay.map { "結帳日：每月\($0)日" } ?? "未設定結帳日")
                                Spacer()
                                Text(card.dueDay.map { "繳款日：每月\($0)日" } ?? "未設定繳款日")
                            }.font(.caption).foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(.vertical, 5)
                        .contextMenu {
                            Button("刪除", role: .destructive) { Task { await delete(card) } }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("信用卡管理")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(AppTheme.champagne)
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showingAdd) {
                CreditCardEditor { bank, name, lastFour, closing, due in
                    await add(bank: bank, name: name, lastFour: lastFour, closing: closing, due: due)
                }.preferredColorScheme(.dark)
            }
            .alert("信用卡資料", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let rows: [CreditCardRecord] = try await client.from("credit_cards")
                .select("id,bank_name,card_name,last_four,closing_day,due_day")
                .eq("is_active", value: true).order("created_at", ascending: false).execute().value
            cards = rows
        } catch { errorMessage = "讀取信用卡失敗：\(error.localizedDescription)" }
    }

    @MainActor private func add(bank: String, name: String, lastFour: String, closing: Int?, due: Int?) async -> Bool {
        do {
            let userID = try await client.auth.session.user.id
            let payload = CreditCardPayload(user_id: userID, bank_name: bank, card_name: name,
                last_four: lastFour.isEmpty ? nil : lastFour, closing_day: closing, due_day: due)
            try await client.from("credit_cards").insert(payload).execute()
            await load()
            return true
        } catch { errorMessage = "新增信用卡失敗：\(error.localizedDescription)"; return false }
    }

    @MainActor private func delete(_ card: CreditCardRecord) async {
        do {
            try await client.from("credit_cards").delete().eq("id", value: card.id.uuidString).execute()
            await load()
        } catch { errorMessage = "刪除信用卡失敗：\(error.localizedDescription)" }
    }
}

private struct CreditCardEditor: View {
    let onSave: (String, String, String, Int?, Int?) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var bank = ""
    @State private var name = ""
    @State private var lastFour = ""
    @State private var closing = ""
    @State private var due = ""
    @State private var error: String?
    @State private var saving = false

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
                Text("只需輸入末四碼，請勿輸入完整卡號或安全碼。")
                    .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("新增信用卡").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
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
        saving = true
        let ok = await onSave(b, n, lastFour, c, d)
        saving = false
        if ok { dismiss() }
    }
}
