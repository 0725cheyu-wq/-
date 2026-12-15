import SwiftUI
import Supabase

private struct WalletAccount: Decodable, Identifiable {
    let id: UUID
    let name: String
    let balance: Double
    let currencyCode: String
    enum CodingKeys: String, CodingKey {
        case id, name, balance
        case currencyCode = "currency_code"
    }
}

private struct WalletAccountPayload: Encodable {
    let user_id: UUID?
    let name: String
    let balance: Double
    let currency_code: String
}

struct WalletView: View {
    let foreignOnly: Bool
    init(foreignOnly: Bool = false) { self.foreignOnly = foreignOnly }
    @State private var accounts: [WalletAccount] = []
    @State private var editingAccount: WalletAccount?
    @State private var showingEditor = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    private let client = SupabaseConfig.client

    private var total: Double { accounts.reduce(0) { $0 + $1.balance } }

    var body: some View {
        NavigationStack {
            List {
                if !foreignOnly {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("現金總額")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text(money(total))
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.champagne)
                        Text("這裡記錄你目前各銀行與手上現金的實際餘額。")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(.vertical, 8)
                }
                }

                Section(foreignOnly ? "外幣帳戶" : "銀行與現金帳戶") {
                    if isLoading {
                        ProgressView("載入錢包…")
                    } else if accounts.isEmpty {
                        ContentUnavailableView(foreignOnly ? "尚未設定外幣" : "尚未建立帳戶", systemImage: "wallet.bifold",
                            description: Text(foreignOnly ? "點選右上角＋，新增銀行及外幣餘額。" : "點選右上角＋，新增銀行帳戶或手上現金。"))
                    } else {
                        ForEach(accounts) { account in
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
                                    Text(money(account.balance))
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
                        }
                    }
                }
                Section {
                    Text("點選帳戶即可修改名稱或目前餘額。股票買賣時也能選擇這裡的帳戶扣款或入帳。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle(foreignOnly ? "外幣設定" : "錢包／現金")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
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
                .select("id,name,balance,currency_code")
                .eq("is_active", value: true)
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

    @MainActor private func save(id: UUID?, name: String, balance: Double, currency: String) async -> Bool {
        do {
            if let id {
                struct UpdatePayload: Encodable {
                    let name: String
                    let balance: Double
                    let currency_code: String
                }
                try await client.from("wallet_accounts")
                    .update(UpdatePayload(name: name, balance: balance, currency_code: currency))
                    .eq("id", value: id.uuidString)
                    .execute()
            } else {
                let userID = try await client.auth.session.user.id
                let payload = WalletAccountPayload(user_id: userID, name: name,
                    balance: balance, currency_code: currency)
                try await client.from("wallet_accounts").insert(payload).execute()
            }
            await load()
            return true
        } catch {
            errorMessage = "儲存帳戶失敗：\(error.localizedDescription)"
            return false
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

    private func money(_ amount: Double) -> String {
        amount.formatted(.currency(code: "TWD").precision(.fractionLength(0)))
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
