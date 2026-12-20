import SwiftUI
import Supabase

private struct WalletAccount: Decodable, Identifiable {
    let id: UUID
    let name: String
    let balance: Double
    let currencyCode: String
    let sortOrder: Int
    enum CodingKeys: String, CodingKey {
        case id, name, balance
        case currencyCode = "currency_code"
        case sortOrder = "sort_order"
    }
}

private struct WalletAccountPayload: Encodable {
    let user_id: UUID?
    let name: String
    let balance: Double
    let currency_code: String
    let sort_order: Int
}

private struct WalletTransferParams: Encodable {
    let p_from_account_id: UUID
    let p_to_account_id: UUID
    let p_amount: Double
}

struct WalletView: View {
    let foreignOnly: Bool
    init(foreignOnly: Bool = false) { self.foreignOnly = foreignOnly }
    @State private var accounts: [WalletAccount] = []
    @State private var editingAccount: WalletAccount?
    @State private var addingAmountAccount: WalletAccount?
    @State private var showingTransfer = false
    @State private var showingEditor = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    private let client = SupabaseConfig.client

    private var currencyTotals: [(code: String, amount: Double)] {
        let grouped = Dictionary(grouping: accounts, by: { $0.currencyCode })
        return grouped.map { (code: $0.key, amount: $0.value.reduce(0) { $0 + $1.balance }) }
            .sorted { $0.code < $1.code }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("各幣別總額") {
                    if isLoading {
                        ProgressView("統計各幣別餘額…")
                    } else if currencyTotals.isEmpty {
                        Text("尚無帳戶餘額")
                            .foregroundStyle(AppTheme.secondaryText)
                    } else {
                        ForEach(currencyTotals, id: \.code) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(currencyName(item.code)).font(.subheadline.weight(.medium))
                                    Text(item.code).font(.caption).foregroundStyle(AppTheme.secondaryText)
                                }
                                Spacer()
                                Text(money(item.amount, currency: item.code))
                                    .font(.system(.body, design: .rounded).weight(.semibold))
                                    .foregroundStyle(AppTheme.champagne)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    Text("不同幣別分開加總，不會將外幣直接換算或混加。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Section(foreignOnly ? "外幣帳戶" : "銀行與現金帳戶") {
                    if isLoading {
                        ProgressView("載入錢包…")
                    } else if accounts.isEmpty {
                        ContentUnavailableView(foreignOnly ? "尚未設定外幣" : "尚未建立帳戶", systemImage: "wallet.bifold",
                            description: Text(foreignOnly ? "點選右上角＋，新增銀行及外幣餘額。" : "點選右上角＋，新增銀行帳戶或手上現金。"))
                    } else {
                        ForEach(accounts) { account in
                            HStack(spacing: 10) {
                                Button {
                                    editingAccount = account
                                    showingEditor = true
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: account.name.contains("現金") ? "banknote" : "building.columns")
                                            .font(.title3)
                                            .foregroundStyle(AppTheme.champagne)
                                            .frame(width: 34)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(account.name)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                            Text(account.currencyCode)
                                                .font(.caption)
                                                .foregroundStyle(AppTheme.secondaryText)
                                        }
                                        Spacer()
                                        Text(account.balance.formatted(.currency(code: account.currencyCode).precision(.fractionLength(0))))
                                            .font(.system(.body, design: .rounded).weight(.semibold))
                                            .foregroundStyle(.primary)
                                    }
                                    .padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("封存", systemImage: "archive") {
                                        Task { await archive(account) }
                                    }.tint(.orange)
                                }

                                Button {
                                    addingAmountAccount = account
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(AppTheme.profit)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("增加\(account.name)餘額")
                            }
                        }
                        .onMove(perform: moveAccounts)
                    }
                }
                Section {
                    Text("點選帳戶即可修改名稱或目前餘額。進入編輯模式可拖曳左側把手調整銀行／帳戶順序。股票買賣時也能選擇這裡的帳戶扣款或入帳。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle(foreignOnly ? "外幣設定" : "錢包／現金")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !foreignOnly {
                        Button {
                            showingTransfer = true
                        } label: {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.title3)
                                .foregroundStyle(AppTheme.champagne)
                        }
                        .disabled(accounts.count < 2)
                        .accessibilityLabel("銀行帳戶轉帳")
                    }
                    Button {
                        editingAccount = nil
                        showingEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(AppTheme.champagne)
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showingEditor, onDismiss: { editingAccount = nil }) {
                WalletAccountEditor(account: editingAccount, foreignOnly: foreignOnly) { id, name, balance, currency in
                    await save(id: id, name: name, balance: balance, currency: currency)
                }
                .preferredColorScheme(.dark)
            }
            .sheet(item: $addingAmountAccount) { account in
                WalletBalanceAdditionEditor(account: account) { amount in
                    await addBalance(to: account, amount: amount)
                }
                .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showingTransfer) {
                WalletTransferEditor(accounts: accounts) { fromID, toID, amount in
                    await transfer(from: fromID, to: toID, amount: amount)
                }
                .preferredColorScheme(.dark)
            }
            .alert("錢包資料", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(AppTheme.champagne)
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let rows: [WalletAccount] = try await client.from("wallet_accounts")
                .select("id,name,balance,currency_code,sort_order")
                .eq("is_active", value: true)
                .order("sort_order", ascending: true)
                .order("created_at", ascending: true)
                .execute().value
            accounts = foreignOnly ? rows.filter { $0.currencyCode != "TWD" } : rows
        } catch is CancellationError {
            // Ignore expected cancellation when SwiftUI ends or replaces a refresh task.
            return
        } catch {
            errorMessage = "讀取錢包失敗：\(error.localizedDescription)"
        }
    }

    @MainActor private func addBalance(to account: WalletAccount, amount: Double) async -> Bool {
        do {
            // Read the latest balance before adding, so this action never replaces it with the entered amount.
            let latest: WalletAccount = try await client.from("wallet_accounts")
                .select("id,name,balance,currency_code,sort_order")
                .eq("id", value: account.id.uuidString)
                .single()
                .execute().value
            struct BalancePayload: Encodable { let balance: Double }
            try await client.from("wallet_accounts")
                .update(BalancePayload(balance: latest.balance + amount))
                .eq("id", value: account.id.uuidString)
                .execute()
            await load()
            return true
        } catch {
            errorMessage = "增加帳戶金額失敗：\(error.localizedDescription)"
            return false
        }
    }

    @MainActor private func transfer(from fromID: UUID, to toID: UUID, amount: Double) async -> Bool {
        do {
            let params = WalletTransferParams(
                p_from_account_id: fromID,
                p_to_account_id: toID,
                p_amount: amount
            )
            try await client.rpc("transfer_wallet_funds", params: params).execute()
            await load()
            return true
        } catch {
            errorMessage = "銀行轉帳失敗：\(error.localizedDescription)"
            return false
        }
    }

    @MainActor private func save(id: UUID?, name: String, balance: Double, currency: String) async -> Bool {
        do {
            if let id {
                struct UpdatePayload: Encodable {
                    let name: String
                    let balance: Double
                    let currency_code: String
                    let sort_order: Int
                }
                let order = accounts.first(where: { $0.id == id })?.sortOrder ?? ((accounts.map { $0.sortOrder }.max() ?? -1) + 1)
                try await client.from("wallet_accounts")
                    .update(UpdatePayload(name: name, balance: balance, currency_code: currency, sort_order: order))
                    .eq("id", value: id.uuidString)
                    .execute()
            } else {
                let userID = try await client.auth.session.user.id
                let nextOrder = (accounts.map { $0.sortOrder }.max() ?? -1) + 1
                let payload = WalletAccountPayload(user_id: userID, name: name,
                    balance: balance, currency_code: currency, sort_order: nextOrder)
                try await client.from("wallet_accounts").insert(payload).execute()
            }
            await load()
            return true
        } catch {
            errorMessage = "儲存帳戶失敗：\(error.localizedDescription)"
            return false
        }
    }


    private func moveAccounts(from source: IndexSet, to destination: Int) {
        accounts.move(fromOffsets: source, toOffset: destination)
        Task { await persistAccountOrder() }
    }

    @MainActor private func persistAccountOrder() async {
        do {
            for (index, account) in accounts.enumerated() {
                struct OrderPayload: Encodable { let sort_order: Int }
                try await client.from("wallet_accounts")
                    .update(OrderPayload(sort_order: index))
                    .eq("id", value: account.id.uuidString)
                    .execute()
            }
            await load()
        } catch {
            errorMessage = "儲存帳戶順序失敗"
            await load()
        }
    }

    @MainActor private func archive(_ account: WalletAccount) async {
        do {
            struct ArchivePayload: Encodable { let is_active: Bool }
            try await client.from("wallet_accounts")
                .update(ArchivePayload(is_active: false))
                .eq("id", value: account.id.uuidString)
                .execute()
            await load()
        } catch {
            errorMessage = "封存帳戶失敗：\(error.localizedDescription)"
        }
    }

    private func money(_ amount: Double, currency: String) -> String {
        amount.formatted(.currency(code: currency).precision(.fractionLength(0)))
    }

    private func currencyName(_ code: String) -> String {
        switch code {
        case "TWD": return "新台幣"
        case "USD": return "美元"
        case "HKD": return "港幣"
        case "CNY": return "人民幣"
        case "JPY": return "日圓"
        default: return code
        }
    }
}

private struct WalletAccountEditor: View {
    let account: WalletAccount?
    let foreignOnly: Bool
    let onSave: (UUID?, String, Double, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var balance: String
    @State private var currency: String
    @State private var error: String?
    @State private var saving = false

    init(account: WalletAccount?, foreignOnly: Bool = false, onSave: @escaping (UUID?, String, Double, String) async -> Bool) {
        self.foreignOnly = foreignOnly
        self.account = account
        self.onSave = onSave
        _name = State(initialValue: account?.name ?? "")
        _balance = State(initialValue: account.map { String($0.balance) } ?? "")
        _currency = State(initialValue: account?.currencyCode ?? "TWD")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("帳戶資料") {
                    TextField("名稱（例如：A銀行、現金）", text: $name)
                    TextField("目前餘額", text: $balance).keyboardType(.decimalPad)
                    Picker("幣別", selection: $currency) {
                        Text("新台幣 TWD").tag("TWD")
                        Text("美元 USD").tag("USD")
                        Text("港幣 HKD").tag("HKD")
                        Text("人民幣 CNY").tag("CNY")
                        Text("日圓 JPY").tag("JPY")
                    }
                }
                Text("請輸入目前帳戶的實際餘額。修改餘額不會改動你的收支紀錄或持股。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle(account == nil ? (foreignOnly ? "新增外幣帳戶" : "新增現金帳戶") : (foreignOnly ? "修改外幣帳戶" : "修改現金帳戶"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }.accessibilityLabel("返回")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }
                        .disabled(saving)
                }
            }
        }
        .tint(AppTheme.champagne)
    }

    private func submit() async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = Double(balance.replacingOccurrences(of: ",", with: ""))
        guard !cleanName.isEmpty else { error = "請輸入帳戶名稱。"; return }
        guard let parsed, parsed >= 0 else { error = "餘額請輸入 0 或正數。"; return }
        saving = true
        let ok = await onSave(account?.id, cleanName, parsed, currency)
        saving = false
        if ok { dismiss() }
    }
}


private struct WalletBalanceAdditionEditor: View {
    let account: WalletAccount
    let onAdd: (Double) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section("增加帳戶餘額") {
                    LabeledContent("帳戶", value: account.name)
                    LabeledContent("目前餘額", value: account.balance.formatted(.currency(code: account.currencyCode).precision(.fractionLength(0))))
                    TextField("要增加的金額", text: $amount)
                        .keyboardType(.decimalPad)
                }
                Text("輸入的金額會加到目前餘額上，不會取代原本金額。若要直接設定完整餘額，請返回帳戶後點選帳戶名稱進行編輯。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("增加金額")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium))
                    }.accessibilityLabel("返回")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "處理中…" : "確認增加") { Task { await submit() } }
                        .disabled(saving)
                }
            }
        }
        .tint(AppTheme.champagne)
    }

    private func submit() async {
        let parsed = Double(amount.replacingOccurrences(of: ",", with: ""))
        guard let parsed, parsed > 0 else {
            error = "請輸入大於 0 的增加金額。"
            return
        }
        saving = true
        let ok = await onAdd(parsed)
        saving = false
        if ok { dismiss() }
    }
}


private struct WalletTransferEditor: View {
    let accounts: [WalletAccount]
    let onTransfer: (UUID, UUID, Double) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var fromID: UUID
    @State private var toID: UUID
    @State private var amount = ""
    @State private var error: String?
    @State private var saving = false

    init(accounts: [WalletAccount], onTransfer: @escaping (UUID, UUID, Double) async -> Bool) {
        self.accounts = accounts
        self.onTransfer = onTransfer
        _fromID = State(initialValue: accounts.first?.id ?? UUID())
        _toID = State(initialValue: accounts.dropFirst().first?.id ?? accounts.first?.id ?? UUID())
    }

    private var fromAccount: WalletAccount? { accounts.first { $0.id == fromID } }
    private var toAccount: WalletAccount? { accounts.first { $0.id == toID } }

    var body: some View {
        NavigationStack {
            Form {
                Section("轉帳帳戶") {
                    Picker("轉出帳戶", selection: $fromID) {
                        ForEach(accounts) { account in
                            Text("\(account.name)（\(account.currencyCode)）").tag(account.id)
                        }
                    }
                    Picker("轉入帳戶", selection: $toID) {
                        ForEach(accounts) { account in
                            Text("\(account.name)（\(account.currencyCode)）").tag(account.id)
                        }
                    }
                }
                Section("轉帳金額") {
                    TextField("輸入轉帳金額", text: $amount)
                        .keyboardType(.decimalPad)
                    if let fromAccount {
                        LabeledContent("轉出帳戶餘額", value: fromAccount.balance.formatted(.number.grouping(.automatic).precision(.fractionLength(0))) + " " + fromAccount.currencyCode)
                    }
                    if let fromAccount, let toAccount, fromAccount.currencyCode != toAccount.currencyCode {
                        Text("兩個帳戶的幣別不同，無法直接轉帳。請先使用相同幣別的帳戶。")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.loss)
                    }
                }
                Text("轉帳會同時扣除轉出帳戶並增加轉入帳戶，不會列入收入或支出。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("銀行轉帳")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium))
                    }.accessibilityLabel("返回")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "轉帳中…" : "確認轉帳") { Task { await submit() } }
                        .disabled(saving || accounts.count < 2)
                }
            }
        }
        .tint(AppTheme.champagne)
    }

    private func submit() async {
        guard fromID != toID else { error = "請選擇不同的轉出與轉入帳戶。"; return }
        guard let fromAccount, let toAccount else { error = "請選擇有效的帳戶。"; return }
        guard fromAccount.currencyCode == toAccount.currencyCode else { error = "兩個帳戶的幣別不同，不能直接轉帳。"; return }
        let parsed = Double(amount.replacingOccurrences(of: ",", with: ""))
        guard let parsed, parsed > 0 else { error = "請輸入大於 0 的轉帳金額。"; return }
        guard parsed <= fromAccount.balance else { error = "轉出帳戶餘額不足。"; return }
        saving = true
        let ok = await onTransfer(fromID, toID, parsed)
        saving = false
        if ok { dismiss() }
    }
}
