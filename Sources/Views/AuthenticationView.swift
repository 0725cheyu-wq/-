import SwiftUI

struct AuthGateView: View {
    @StateObject private var auth = AuthManager()

    var body: some View {
        Group {
            if auth.isLoading {
                ZStack {
                    AppTheme.background.ignoresSafeArea()
                    ProgressView("正在確認登入狀態…")
                        .tint(AppTheme.champagne)
                        .foregroundStyle(.white)
                }
            } else if auth.isAuthenticated {
                ContentView {
                    Task { await auth.signOut() }
                }
            } else {
                AuthenticationView(auth: auth)
            }
        }
        .preferredColorScheme(.dark)
        .onOpenURL { url in
            Task { await auth.handleAuthCallback(url) }
        }
    }
}

private struct AuthenticationView: View {
    @ObservedObject var auth: AuthManager
    @State private var isCreatingAccount = false
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer()

                Image(systemName: "building.columns.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(AppTheme.champagne)

                VStack(spacing: 8) {
                    Text("Personal Finance")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.white)
                    Text(isCreatingAccount ? "建立帳號，開始管理你的財務" : "登入以查看你的個人財務資料")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                VStack(spacing: 14) {
                    TextField("電子郵件", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(15)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12))

                    SecureField("密碼（至少 6 個字元）", text: $password)
                        .textContentType(isCreatingAccount ? .newPassword : .password)
                        .padding(15)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                }

                if let message = auth.statusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.profit)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let message = auth.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.loss)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    Task {
                        if isCreatingAccount {
                            await auth.signUp(email: email, password: password)
                        } else {
                            await auth.signIn(email: email, password: password)
                        }
                    }
                } label: {
                    HStack {
                        if auth.isBusy { ProgressView().tint(AppTheme.background) }
                        Text(isCreatingAccount ? "註冊帳號" : "登入")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(15)
                    .foregroundStyle(AppTheme.background)
                    .background(AppTheme.champagne, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(auth.isBusy || !isValidInput)

                Button(isCreatingAccount ? "已有帳號？返回登入" : "還沒有帳號？立即註冊") {
                    isCreatingAccount.toggle()
                    auth.errorMessage = nil
                    auth.statusMessage = nil
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(AppTheme.champagne)

                Spacer()
                Text("你的資料會透過 Supabase 帳號進行管理")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(24)
            .background(AppTheme.background.ignoresSafeArea())
        }
    }

    private var isValidInput: Bool {
        email.contains("@") && password.count >= 6
    }
}

private struct DeleteCurrentMonthTransactionsParams: Encodable {
    let p_delete_income: Bool
    let p_delete_expense: Bool
}

struct SettingsView: View {
    let onSignOut: () -> Void
    @AppStorage("overview.showCash") private var showCash = true
    @AppStorage("overview.showInvestments") private var showInvestments = true
    @AppStorage("overview.showCrypto") private var showCrypto = true
    @AppStorage("overview.showInsurance") private var showInsurance = true
    @AppStorage("overview.showOtherAssets") private var showOtherAssets = true
    @AppStorage("overview.showCreditCardDebt") private var showCreditCardDebt = true
    @AppStorage("navigation.enabledFeatures") private var enabledRaw = "transactions,investments,creditCards,wallet"
    @AppStorage("navigation.featureOrder") private var orderRaw = "transactions,investments,creditCards,wallet"
    @State private var orderedFeatures = NavigationFeature.defaultOrder
    @State private var deleteIncome = false
    @State private var deleteExpense = false
    @State private var showingDeleteConfirmation = false
    @State private var showingClearAllConfirmation = false
    @State private var isDeletingCurrentMonth = false
    @State private var isClearingAllData = false
    @State private var deletionAlert: String?
    @AppStorage("data.refreshToken") private var dataRefreshToken = 0
    private let client = SupabaseConfig.client

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(orderedFeatures) { feature in
                        Toggle(isOn: enabledBinding(for: feature)) {
                            Label(feature.title, systemImage: feature.symbol)
                        }
                    }
                    .onMove(perform: moveFeatures)
                } header: {
                    Text("功能選單")
                } footer: {
                    Text("開啟的功能會出現在底部選單；拖曳右側把手可調整順序。總覽與更多固定顯示。")
                }

                Section {
                    Toggle("現金", isOn: $showCash)
                    Toggle("股票及 ETF", isOn: $showInvestments)
                    Toggle("加密貨幣", isOn: $showCrypto)
                    Toggle("保險", isOn: $showInsurance)
                    Toggle("其他資產", isOn: $showOtherAssets)
                    Toggle("信用卡負債", isOn: $showCreditCardDebt)
                } header: {
                    Text("總覽卡片")
                } footer: {
                    Text("這裡只控制總覽頁面的資產卡片，不會影響底部功能選單，也不會刪除資料。")
                }

                Section {
                    Toggle("收入紀錄", isOn: $deleteIncome)
                    Toggle("支出紀錄", isOn: $deleteExpense)
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        if isDeletingCurrentMonth {
                            Label("刪除中…", systemImage: "hourglass")
                        } else {
                            Label("刪除所選本月資料", systemImage: "trash")
                        }
                    }
                    .disabled(isDeletingCurrentMonth || (!deleteIncome && !deleteExpense))
                } header: {
                    Text("刪除本月資料")
                } footer: {
                    Text("收入與支出可分開勾選。只會刪除本月所選紀錄，並同步調整相關錢包餘額；其他月份及未勾選的紀錄不受影響。")
                }

                Section {
                    Button(role: .destructive) {
                        showingClearAllConfirmation = true
                    } label: {
                        if isClearingAllData {
                            Label("清空中…", systemImage: "hourglass")
                        } else {
                            Label("清空所有資料", systemImage: "trash.slash")
                        }
                    }
                    .disabled(isClearingAllData || isDeletingCurrentMonth)
                } header: {
                    Text("清空所有資料")
                } footer: {
                    Text("會永久刪除所有月份的收支、錢包、信用卡、投資、保險、預算、報表及自訂分類；登入帳號會保留。此操作無法復原。")
                }

                Section("帳號") {
                    Button(role: .destructive, action: onSignOut) {
                        Label("登出帳號", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .foregroundStyle(.white)
            .tint(AppTheme.champagne)
            .navigationTitle("設定")
            .onAppear { orderedFeatures = NavigationFeature.decodeOrder(orderRaw) }
            .confirmationDialog(
                "確定刪除本月所選紀錄？",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("刪除所選紀錄", role: .destructive) {
                    Task { await deleteCurrentMonthRecords() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("此操作無法復原。只會刪除本月勾選的收入或支出，並同步回復錢包餘額。")
            }
            .confirmationDialog(
                "確定清空這個帳號的所有財務資料？",
                isPresented: $showingClearAllConfirmation,
                titleVisibility: .visible
            ) {
                Button("永久清空所有資料", role: .destructive) {
                    Task { await clearAllUserData() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("所有月份的收支、錢包帳戶、信用卡、投資、股息、保險、預算、報表、資產歷史及自訂分類都會刪除。登入帳號保留，資料無法復原。")
            }
            .alert("資料刪除結果", isPresented: Binding(
                get: { deletionAlert != nil },
                set: { if !$0 { deletionAlert = nil } }
            )) {
                Button("知道了", role: .cancel) { deletionAlert = nil }
            } message: {
                Text(deletionAlert ?? "")
            }
        }
    }

    @MainActor
    private func deleteCurrentMonthRecords() async {
        guard deleteIncome || deleteExpense else { return }
        isDeletingCurrentMonth = true
        defer { isDeletingCurrentMonth = false }

        do {
            let deletedCount: Int = try await client.rpc(
                "delete_current_month_transactions",
                params: DeleteCurrentMonthTransactionsParams(
                    p_delete_income: deleteIncome,
                    p_delete_expense: deleteExpense
                )
            ).execute().value

            dataRefreshToken += 1
            deleteIncome = false
            deleteExpense = false
            deletionAlert = deletedCount == 0
                ? "本月沒有符合所選條件的紀錄。"
                : "已刪除本月所選紀錄，共 \(deletedCount) 筆。錢包餘額已調整；若沖回金額超過現有餘額，餘額會歸零，不會阻擋刪除。"
        } catch {
            deletionAlert = "刪除失敗：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func clearAllUserData() async {
        isClearingAllData = true
        defer { isClearingAllData = false }
        do {
            let deletedCount: Int = try await client.rpc("clear_all_user_data").execute().value
            dataRefreshToken += 1
            deleteIncome = false
            deleteExpense = false
            deletionAlert = "已清空所有財務資料，共刪除或清除 \(deletedCount) 筆資料。你的登入帳號已保留。"
        } catch {
            deletionAlert = "清空失敗：\(error.localizedDescription)"
        }
    }

    private func enabledBinding(for feature: NavigationFeature) -> Binding<Bool> {
        Binding(
            get: { NavigationFeature.decodeEnabled(enabledRaw).contains(feature) },
            set: { isEnabled in
                var enabled = NavigationFeature.decodeEnabled(enabledRaw)
                if isEnabled { enabled.insert(feature) } else { enabled.remove(feature) }
                enabledRaw = NavigationFeature.decodeOrder(orderRaw).filter { enabled.contains($0) }.map(\.rawValue).joined(separator: ",")
            }
        )
    }

    private func moveFeatures(from source: IndexSet, to destination: Int) {
        orderedFeatures.move(fromOffsets: source, toOffset: destination)
        orderRaw = orderedFeatures.map(\.rawValue).joined(separator: ",")
        let enabled = NavigationFeature.decodeEnabled(enabledRaw)
        enabledRaw = orderedFeatures.filter { enabled.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
}
