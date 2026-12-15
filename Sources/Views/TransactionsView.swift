import SwiftUI
import Supabase

private struct FinanceTransaction: Decodable, Identifiable {
    let id: UUID
    let userID: UUID
    let kind: String
    let occurredOn: String
    let name: String
    let totalAmount: Double
    let currencyCode: String
    let note: String?
    let walletAccountID: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case kind
        case occurredOn = "occurred_on"
        case name
        case totalAmount = "total_amount"
        case currencyCode = "currency_code"
        case note
        case walletAccountID = "wallet_account_id"
    }
}

private struct TransactionWalletAccount: Decodable, Identifiable {
    let id: UUID
    let name: String
    let balance: Double
    let currencyCode: String
    enum CodingKeys: String, CodingKey {
        case id, name, balance
        case currencyCode = "currency_code"
    }
}

private struct TransactionPaymentSplit: Decodable {
    let transactionID: UUID
    let paymentMethod: String
    enum CodingKeys: String, CodingKey {
        case transactionID = "transaction_id"
        case paymentMethod = "payment_method"
    }
}

private struct TransactionCreditCard: Decodable, Identifiable {
    let id: UUID
    let bankName: String
    let cardName: String
    let lastFour: String?
    enum CodingKeys: String, CodingKey {
        case id
        case bankName = "bank_name"
        case cardName = "card_name"
        case lastFour = "last_four"
    }
}

private struct SaveCardPurchaseParams: Encodable {
    let p_credit_card_id: UUID
    let p_occurred_on: String
    let p_name: String
    let p_total_amount: Double
    let p_note: String?
}

private struct SaveWalletTransactionParams: Encodable {
    let p_transaction_id: UUID?
    let p_wallet_account_id: UUID
    let p_kind: String
    let p_occurred_on: String
    let p_name: String
    let p_total_amount: Double
    let p_note: String?
}

private struct DeleteWalletTransactionParams: Encodable {
    let p_transaction_id: UUID
}

struct TransactionsView: View {
    @State private var transactions: [FinanceTransaction] = []
    @State private var walletAccounts: [TransactionWalletAccount] = []
    @State private var creditCards: [TransactionCreditCard] = []
    @State private var creditCardTransactionIDs: Set<UUID> = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var showingEditor = false
    @State private var editingTransaction: FinanceTransaction?
    @State private var deletingTransaction: FinanceTransaction?
    @State private var errorMessage: String?

    private let client = SupabaseConfig.client

    private var incomeTotal: Double {
        transactions.filter { $0.kind == "income" }.reduce(0) { $0 + $1.totalAmount }
    }

    private var expenseTotal: Double {
        transactions.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.totalAmount }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    summaryCards

                    HStack {
                        Text("交易紀錄")
                            .font(.headline)
                            .foregroundStyle(AppTheme.champagne)
                        Spacer()
                        Text("\(transactions.count) 筆")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    if isLoading {
                        ProgressView("正在載入收支資料…")
                            .tint(AppTheme.champagne)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    } else if transactions.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(transactions) { transaction in
                                transactionRow(transaction)
                                    .contentShape(Rectangle())
                                     .onTapGesture {
                                        if !creditCardTransactionIDs.contains(transaction.id) {
                                            editingTransaction = transaction
                                            showingEditor = true
                                        }
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            deletingTransaction = transaction
                                        } label: {
                                            Label("刪除", systemImage: "trash")
                                        }
                                        if !creditCardTransactionIDs.contains(transaction.id) {
                                            Button {
                                                editingTransaction = transaction
                                                showingEditor = true
                                            } label: {
                                                Label("編輯", systemImage: "pencil")
                                            }
                                            .tint(AppTheme.champagne)
                                        }
                                    }
                                    .contextMenu {
                                        if !creditCardTransactionIDs.contains(transaction.id) {
                                            Button {
                                                editingTransaction = transaction
                                                showingEditor = true
                                            } label: {
                                                Label("編輯", systemImage: "pencil")
                                            }
                                        }
                                        Button(role: .destructive) {
                                            deletingTransaction = transaction
                                        } label: {
                                            Label("刪除", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("收支管理")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editingTransaction = nil
                        showingEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(AppTheme.champagne)
                    }
                    .accessibilityLabel("新增收支")
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .refreshable { await loadTransactions() }
            .task { await loadTransactions() }
            .sheet(isPresented: $showingEditor, onDismiss: {
                editingTransaction = nil
            }) {
                TransactionEditorView(transaction: editingTransaction, accounts: walletAccounts, cards: creditCards) { kind, name, amount, date, note, source, accountID, cardID in
                    await saveTransaction(kind: kind, name: name, amount: amount, date: date, note: note, source: source, accountID: accountID, cardID: cardID)
                }
                .preferredColorScheme(.dark)
            }
            .confirmationDialog(
                "確定刪除這筆紀錄？",
                isPresented: Binding(
                    get: { deletingTransaction != nil },
                    set: { if !$0 { deletingTransaction = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("刪除紀錄", role: .destructive) {
                    if let item = deletingTransaction {
                        Task { await deleteTransaction(item) }
                    }
                    deletingTransaction = nil
                }
                Button("取消", role: .cancel) { deletingTransaction = nil }
            }
            .alert("收支功能", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var summaryCards: some View {
        HStack(spacing: 10) {
            summaryCard(title: "收入", amount: incomeTotal, color: AppTheme.profit, symbol: "arrow.down.left")
            summaryCard(title: "支出", amount: expenseTotal, color: AppTheme.loss, symbol: "arrow.up.right")
        }
    }

    private func summaryCard(title: String, amount: Double, color: Color, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.subheadline)
                .foregroundStyle(color)
            Text(amount, format: .currency(code: "TWD").precision(.fractionLength(0)))
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 38))
                .foregroundStyle(AppTheme.champagne)
            Text("還沒有收支紀錄")
                .font(.headline)
                .foregroundStyle(.white)
            Text("點擊右上角＋，新增第一筆收入或支出。")
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 20)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func transactionRow(_ item: FinanceTransaction) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind == "income" ? "arrow.down.left" : "arrow.up.right")
                .font(.headline)
                .foregroundStyle(item.kind == "income" ? AppTheme.profit : AppTheme.loss)
                .frame(width: 42, height: 42)
                .background(AppTheme.elevatedSurface, in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Text(item.occurredOn + (item.note.map { " · " + $0 } ?? ""))
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(item.kind == "income" ? "+" : "−")\(item.totalAmount, format: .number.precision(.fractionLength(0...2)))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(item.kind == "income" ? AppTheme.profit : AppTheme.loss)
                .monospacedDigit()
        }
        .padding(14)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    @MainActor
    private func loadTransactions() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let rows: [FinanceTransaction] = try await client
                .from("transactions")
                .select("id,user_id,kind,occurred_on,name,total_amount,currency_code,note,wallet_account_id")
                .order("occurred_on", ascending: false)
                .execute()
                .value
            transactions = rows
            let splits: [TransactionPaymentSplit] = try await client.from("transaction_splits")
                .select("transaction_id,payment_method")
                .eq("payment_method", value: "credit_card")
                .execute().value
            creditCardTransactionIDs = Set(splits.map(\.transactionID))
            let accounts: [TransactionWalletAccount] = try await client.from("wallet_accounts")
                .select("id,name,balance,currency_code")
                .eq("is_active", value: true)
                .order("created_at", ascending: true)
                .execute().value
            walletAccounts = accounts
            let cards: [TransactionCreditCard] = try await client.from("credit_cards")
                .select("id,bank_name,card_name,last_four")
                .eq("is_active", value: true)
                .order("created_at", ascending: true)
                .execute().value
            creditCards = cards
        } catch is CancellationError {
            // Ignore expected cancellation when SwiftUI ends or replaces a refresh task.
            return
        } catch {
            errorMessage = "讀取收支資料失敗：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func saveTransaction(kind: String, name: String, amount: Double, date: Date, note: String, source: String, accountID: UUID?, cardID: UUID?) async -> Bool {
        guard amount > 0, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "請輸入項目名稱及大於 0 的金額。"
            return false
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let dateString = formatter.string(from: date)
            let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
            if kind == "expense" && source == "credit_card" {
                guard editingTransaction == nil else {
                    errorMessage = "目前信用卡消費紀錄請到「信用卡」頁面管理，避免重複計入。"
                    return false
                }
                guard let cardID else {
                    errorMessage = "請選擇要使用的信用卡。"
                    return false
                }
                let params = SaveCardPurchaseParams(p_credit_card_id: cardID, p_occurred_on: dateString,
                    p_name: cleanName, p_total_amount: amount, p_note: cleanNote)
                try await client.rpc("record_credit_card_purchase", params: params).execute()
            } else {
                guard let accountID else {
                    errorMessage = "請選擇銀行或現金帳戶。"
                    return false
                }
                let params = SaveWalletTransactionParams(
                    p_transaction_id: editingTransaction?.id,
                    p_wallet_account_id: accountID,
                    p_kind: kind,
                    p_occurred_on: dateString,
                    p_name: cleanName,
                    p_total_amount: amount,
                    p_note: cleanNote
                )
                try await client.rpc("save_wallet_transaction", params: params).execute()
            }
            await loadTransactions()
            return true
        } catch {
            errorMessage = "儲存失敗：\(error.localizedDescription)"
            return false
        }
    }

    @MainActor
    private func deleteTransaction(_ item: FinanceTransaction) async {
        do {
            try await client.rpc("delete_wallet_transaction",
                params: DeleteWalletTransactionParams(p_transaction_id: item.id)).execute()
            await loadTransactions()
        } catch {
            errorMessage = "刪除失敗：\(error.localizedDescription)"
        }
    }
}

private struct TransactionEditorView: View {
    let transaction: FinanceTransaction?
    let accounts: [TransactionWalletAccount]
    let cards: [TransactionCreditCard]
    let onSave: (String, String, Double, Date, String, String, UUID?, UUID?) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var kind: String
    @State private var name: String
    @State private var amountText: String
    @State private var date: Date
    @State private var note: String
    @State private var accountID: UUID?
    @State private var cardID: UUID?
    @State private var source: String
    @State private var isSaving = false
    @State private var localError: String?

    private var twdAccounts: [TransactionWalletAccount] { accounts.filter { $0.currencyCode == "TWD" } }

    init(transaction: FinanceTransaction?, accounts: [TransactionWalletAccount], cards: [TransactionCreditCard],
         onSave: @escaping (String, String, Double, Date, String, String, UUID?, UUID?) async -> Bool) {
        self.transaction = transaction
        self.accounts = accounts
        self.cards = cards
        self.onSave = onSave
        _kind = State(initialValue: transaction?.kind ?? "expense")
        _name = State(initialValue: transaction?.name ?? "")
        _amountText = State(initialValue: transaction.map { String($0.totalAmount) } ?? "")
        _date = State(initialValue: transaction.flatMap { Self.parseDate($0.occurredOn) } ?? Date())
        _note = State(initialValue: transaction?.note ?? "")
        _accountID = State(initialValue: transaction?.walletAccountID ?? accounts.first(where: { $0.currencyCode == "TWD" })?.id)
        _cardID = State(initialValue: cards.first?.id)
        _source = State(initialValue: "wallet")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("類型") {
                    Picker("收支類型", selection: $kind) {
                        Text("支出").tag("expense")
                        Text("收入").tag("income")
                    }.pickerStyle(.segmented)
                    .onChange(of: kind) { _, value in
                        if value == "income" { source = "wallet" }
                    }
                }

                if kind == "expense" {
                    Section("付款方式") {
                        Picker("使用方式", selection: $source) {
                            Text("現金／銀行帳戶").tag("wallet")
                            Text("信用卡").tag("credit_card")
                        }.pickerStyle(.segmented)
                    }
                }

                if kind == "income" || source == "wallet" {
                    Section(kind == "income" ? "入帳帳戶" : "扣款帳戶") {
                        if twdAccounts.isEmpty {
                            Text("請先到「錢包」新增 TWD 銀行或現金帳戶。").foregroundStyle(AppTheme.loss)
                        } else {
                            Picker("選擇帳戶", selection: $accountID) {
                                ForEach(twdAccounts) { account in
                                    Text("\(account.name)（餘額 \(account.balance.formatted(.number.precision(.fractionLength(0...2))))）")
                                        .tag(Optional(account.id))
                                }
                            }
                        }
                    }
                } else {
                    Section("使用信用卡") {
                        if cards.isEmpty {
                            Text("請先到「信用卡」新增信用卡。").foregroundStyle(AppTheme.loss)
                        } else {
                            Picker("選擇信用卡", selection: $cardID) {
                                ForEach(cards) { card in
                                    Text("\(card.bankName) \(card.cardName)\(card.lastFour.map { "（末四碼 \($0)）" } ?? "")")
                                        .tag(Optional(card.id))
                                }
                            }
                        }
                    }
                }

                Section("基本資料") {
                    TextField("項目名稱（例如：薪資、午餐）", text: $name)
                    TextField("金額（新台幣）", text: $amountText).keyboardType(.decimalPad)
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                    TextField("備註（選填）", text: $note, axis: .vertical).lineLimit(2...4)
                }

                if let localError {
                    Section { Text(localError).font(.footnote).foregroundStyle(AppTheme.loss) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle(transaction == nil ? "新增收支" : "編輯收支")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }.accessibilityLabel("返回").foregroundStyle(AppTheme.champagne)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSaving { ProgressView().tint(AppTheme.champagne) } else { Text("儲存") }
                    }
                    .disabled(isSaving || (kind == "income" || source == "wallet" ? twdAccounts.isEmpty || accountID == nil : cards.isEmpty || cardID == nil))
                    .foregroundStyle(AppTheme.champagne)
                }
            }
        }.tint(AppTheme.champagne)
    }

    private func submit() async {
        guard let amount = Double(amountText.replacingOccurrences(of: ",", with: "")), amount > 0 else {
            localError = "請輸入有效且大於 0 的金額。"; return
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            localError = "請輸入項目名稱。"; return
        }
        if kind == "income" || source == "wallet" {
            guard let id = accountID, twdAccounts.contains(where: { $0.id == id }) else {
                localError = "請選擇 TWD 銀行／現金帳戶。"; return
            }
        } else if cardID == nil {
            localError = "請先選擇信用卡。"; return
        }
        isSaving = true
        let saved = await onSave(kind, name, amount, date, note, source, accountID, cardID)
        isSaving = false
        if saved { dismiss() }
    }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }
}
