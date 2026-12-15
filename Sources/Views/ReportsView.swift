import SwiftUI
import Supabase
import UIKit

private struct ReportTransaction: Codable, Decodable, Identifiable {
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
        case id, kind, name, note
        case userID = "user_id"
        case occurredOn = "occurred_on"
        case totalAmount = "total_amount"
        case currencyCode = "currency_code"
        case walletAccountID = "wallet_account_id"
    }
}

private struct ReportPaymentSplit: Decodable {
    let transactionID: UUID
    let paymentMethod: String
    enum CodingKeys: String, CodingKey {
        case transactionID = "transaction_id"
        case paymentMethod = "payment_method"
    }
}

private struct ReportWallet: Decodable, Identifiable {
    let id: UUID
    let name: String
}

struct ReportsView: View {
    @State private var allRows: [ReportTransaction] = []
    @State private var paymentMethods: [UUID: String] = [:]
    @State private var selectedYear = Calendar.current.component(.year, from: .now)
    @State private var selectedMonth = Calendar.current.component(.month, from: .now)
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var shareURL: URL?
    @State private var showingShare = false
    private let client = SupabaseConfig.client
    private let calendar = Calendar.current

    private var currentYear: Int { calendar.component(.year, from: .now) }
    private var currentMonth: Int { calendar.component(.month, from: .now) }
    private var availableYears: [Int] {
        let years = Set(allRows.compactMap { yearMonth($0.occurredOn)?.year }).union([currentYear])
        return years.filter { $0 <= currentYear }.sorted(by: >)
    }
    private var availableMonths: [Int] {
        let cap = selectedYear == currentYear ? currentMonth : 12
        let monthsWithData = Set(allRows.compactMap { value -> Int? in
            guard let parts = yearMonth(value.occurredOn), parts.year == selectedYear else { return nil }
            return parts.month
        })
        return (1...cap).filter { $0 == currentMonth && selectedYear == currentYear || monthsWithData.contains($0) }
    }
    private var monthRows: [ReportTransaction] {
        allRows.filter {
            guard let parts = yearMonth($0.occurredOn) else { return false }
            return parts.year == selectedYear && parts.month == selectedMonth && !isFuture($0.occurredOn)
        }.sorted { $0.occurredOn == $1.occurredOn ? $0.name.localizedCompare($1.name) == .orderedAscending : $0.occurredOn < $1.occurredOn }
    }
    private var expenses: [ReportTransaction] { monthRows.filter { $0.kind == "expense" } }
    private var incomes: [ReportTransaction] { monthRows.filter { $0.kind == "income" } }
    private var expenseTotal: Double { expenses.reduce(0) { $0 + $1.totalAmount } }
    private var incomeTotal: Double { incomes.reduce(0) { $0 + $1.totalAmount } }
    private var expenseDays: [String] { Array(Set(expenses.map(\.occurredOn))).sorted() }

    var body: some View {
        List {
            Section("選擇年度") {
                Picker("年度", selection: $selectedYear) {
                    ForEach(availableYears, id: \.self) { year in Text("\(year) 年").tag(year) }
                }
                .onChange(of: selectedYear) { _, year in
                    let maxMonth = year == currentYear ? currentMonth : 12
                    selectedMonth = min(selectedMonth, maxMonth)
                    if !availableMonths.contains(selectedMonth) { selectedMonth = availableMonths.last ?? maxMonth }
                }
            }
            Section("選擇月份") {
                if availableMonths.isEmpty {
                    Text("這個年度目前沒有可查看的月份資料。").foregroundStyle(AppTheme.secondaryText)
                } else {
                    Picker("月份", selection: $selectedMonth) {
                        ForEach(availableMonths, id: \.self) { month in Text("\(month) 月").tag(month) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Section("月報摘要") {
                HStack { Text("本月總支出"); Spacer(); Text(money(expenseTotal)).foregroundStyle(AppTheme.loss) }
                HStack { Text("本月總收入"); Spacer(); Text(money(incomeTotal)).foregroundStyle(AppTheme.profit) }
                HStack { Text("本月結餘"); Spacer(); Text(money(incomeTotal - expenseTotal)) }
                Text("共 \(monthRows.count) 筆收支紀錄")
                    .font(.caption).foregroundStyle(AppTheme.secondaryText)
            }
            Section("支出明細") {
                if expenses.isEmpty { Text("本月沒有支出紀錄").foregroundStyle(AppTheme.secondaryText) }
                ForEach(expenseDays, id: \.self) { day in
                    let rows = expenses.filter { $0.occurredOn == day }
                    VStack(alignment: .leading, spacing: 7) {
                        Text(day).font(.headline)
                        ForEach(rows) { row in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.name)
                                    Text(paymentMethods[row.id] ?? "未記錄付款方式")
                                        .font(.caption).foregroundStyle(AppTheme.secondaryText)
                                }
                                Spacer()
                                Text(money(row.totalAmount)).monospacedDigit()
                            }
                        }
                        HStack {
                            Text("本日消費總金額").fontWeight(.semibold)
                            Spacer()
                            Text(money(rows.reduce(0) { $0 + $1.totalAmount })).fontWeight(.semibold)
                        }
                        .padding(.top, 3)
                    }
                    .padding(.vertical, 4)
                }
                HStack {
                    Text("本月總支出").fontWeight(.bold)
                    Spacer()
                    Text(money(expenseTotal)).fontWeight(.bold).foregroundStyle(AppTheme.loss)
                }
            }
            Section("收入明細") {
                if incomes.isEmpty { Text("本月沒有收入紀錄").foregroundStyle(AppTheme.secondaryText) }
                ForEach(incomes) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.name)
                            Text(row.occurredOn).font(.caption).foregroundStyle(AppTheme.secondaryText)
                        }
                        Spacer()
                        Text(money(row.totalAmount)).foregroundStyle(AppTheme.profit).monospacedDigit()
                    }
                }
                HStack {
                    Text("本月總收入").fontWeight(.bold)
                    Spacer()
                    Text(money(incomeTotal)).fontWeight(.bold).foregroundStyle(AppTheme.profit)
                }
            }
            Section {
                Button { exportPDF() } label: {
                    Label("輸出 PDF 並分享", systemImage: "doc.richtext")
                }
                .disabled(isLoading)
                Button { exportBackup() } label: {
                    Label("備份本月資料（JSON）", systemImage: "externaldrive")
                }
                .disabled(isLoading || monthRows.isEmpty)
            }
            if isLoading {
                Section { ProgressView("正在載入報表…").tint(AppTheme.champagne) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background)
        .navigationTitle("年／月報表")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showingShare, onDismiss: { shareURL = nil }) {
            if let shareURL { ReportShareSheet(items: [shareURL]) }
        }
        .alert("報表", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("知道了", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private func yearMonth(_ value: String) -> (year: Int, month: Int)? {
        let pieces = value.split(separator: "-")
        guard pieces.count >= 2, let y = Int(pieces[0]), let m = Int(pieces[1]) else { return nil }
        return (y, m)
    }

    private func isFuture(_ value: String) -> Bool {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: String(value.prefix(10))) else { return false }
        return calendar.startOfDay(for: date) > calendar.startOfDay(for: .now)
    }

    private func money(_ amount: Double) -> String {
        amount.formatted(.currency(code: "TWD").precision(.fractionLength(0...2)))
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let userID = try await client.auth.session.user.id
            let rows: [ReportTransaction] = try await client.from("transactions")
                .select("id,user_id,kind,occurred_on,name,total_amount,currency_code,note,wallet_account_id")
                .eq("user_id", value: userID.uuidString)
                .order("occurred_on", ascending: false).execute().value
            let splits: [ReportPaymentSplit] = try await client.from("transaction_splits")
                .select("transaction_id,payment_method").execute().value
            var methods: [UUID: String] = [:]
            for split in splits {
                methods[split.transactionID] = split.paymentMethod == "credit_card" ? "信用卡" : "銀行／現金帳戶"
            }
            allRows = rows.filter { !isFuture($0.occurredOn) }
            paymentMethods = methods
            if !availableYears.contains(selectedYear) { selectedYear = currentYear }
            if !availableMonths.contains(selectedMonth) { selectedMonth = availableMonths.last ?? currentMonth }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = "讀取報表失敗：\(error.localizedDescription)"
        }
    }

    private func exportBackup() {
        do {
            let payload = monthRows
            let data = try JSONEncoder.prettyEncoder.encode(payload)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(String(format: "PersonalFinance-%04d-%02d-backup.json", selectedYear, selectedMonth))
            try data.write(to: url, options: .atomic)
            shareURL = url
            showingShare = true
        } catch { errorMessage = "建立備份失敗：\(error.localizedDescription)" }
    }

    private func exportPDF() {
        let title = "\(selectedYear) 年 \(selectedMonth) 月收支明細"
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(String(format: "PersonalFinance-%04d-%02d-report.pdf", selectedYear, selectedMonth))
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let bodyFont = UIFont.systemFont(ofSize: 10)
        let headingFont = UIFont.boldSystemFont(ofSize: 12)
        let titleFont = UIFont.boldSystemFont(ofSize: 20)
        let attributes: (UIFont) -> [NSAttributedString.Key: Any] = { font in
            [.font: font, .foregroundColor: UIColor.black, .paragraphStyle: paragraph]
        }
        let pdfRows = renderer.pdfData { context in
            context.beginPage()
            var y: CGFloat = 42
            let left: CGFloat = 36
            let width: CGFloat = 523
            func draw(_ text: String, font: UIFont = bodyFont, height: CGFloat = 18) {
                let rect = CGRect(x: left, y: y, width: width, height: height)
                (text as NSString).draw(in: rect, withAttributes: attributes(font))
                y += height
                if y > 790 {
                    context.beginPage()
                    y = 42
                }
            }
            draw(title, font: titleFont, height: 34)
            draw("支出明細", font: headingFont, height: 24)
            draw("日期                         商品                         付款方式                         金額", font: headingFont)
            for day in expenseDays {
                let daily = expenses.filter { $0.occurredOn == day }
                for row in daily {
                    let method = paymentMethods[row.id] ?? "未記錄"
                    draw("\(day)     \(row.name)     \(method)     \(money(row.totalAmount))")
                }
                draw("本日消費總金額：\(money(daily.reduce(0) { $0 + $1.totalAmount }))", font: headingFont, height: 22)
            }
            draw("本月總支出：\(money(expenseTotal))", font: titleFont, height: 34)
            draw("收入明細", font: headingFont, height: 24)
            draw("項目                                                   時間                                  金額", font: headingFont)
            for row in incomes {
                draw("\(row.name)                                      \(row.occurredOn)                         \(money(row.totalAmount))")
            }
            draw("本月總收入：\(money(incomeTotal))", font: titleFont, height: 34)
        }
        do {
            try pdfRows.write(to: url, options: .atomic)
            shareURL = url
            showingShare = true
        } catch { errorMessage = "輸出 PDF 失敗：\(error.localizedDescription)" }
    }
}

private extension JSONEncoder {
    static var prettyEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

private struct ReportShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
