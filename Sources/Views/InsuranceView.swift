import SwiftUI
import Supabase
import UserNotifications

private struct InsurancePolicy: Decodable, Identifiable {
    let id: UUID
    let companyName: String
    let policyName: String
    let insuranceType: String
    let insuredPerson: String?
    let premiumAmount: Double
    let currencyCode: String
    let paymentCycle: String
    let nextPaymentDate: String
    let coverageAmount: Double?
    let coverageStart: String?
    let coverageEnd: String?
    let note: String?
    enum CodingKeys: String, CodingKey {
        case id, note
        case companyName = "company_name"
        case policyName = "policy_name"
        case insuranceType = "insurance_type"
        case insuredPerson = "insured_person"
        case premiumAmount = "premium_amount"
        case currencyCode = "currency_code"
        case paymentCycle = "payment_cycle"
        case nextPaymentDate = "next_payment_date"
        case coverageAmount = "coverage_amount"
        case coverageStart = "coverage_start"
        case coverageEnd = "coverage_end"
    }
}

private struct InsurancePayload: Encodable {
    let user_id: UUID
    let company_name: String
    let policy_name: String
    let insurance_type: String
    let insured_person: String?
    let premium_amount: Double
    let currency_code: String
    let payment_cycle: String
    let next_payment_date: String
    let coverage_amount: Double?
    let coverage_start: String?
    let coverage_end: String?
    let note: String?
}

struct InsuranceView: View {
    @State private var policies: [InsurancePolicy] = []
    @State private var editing: InsurancePolicy?
    @State private var showingAdd = false
    @State private var loading = true
    @State private var error: String?
    private let client = SupabaseConfig.client

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    ProgressView("載入保單…")
                } else if policies.isEmpty {
                    ContentUnavailableView("尚無保單", systemImage: "shield.lefthalf.filled",
                        description: Text("點選右上角＋，新增保單及扣款週期。"))
                } else {
                    ForEach(policies) { policy in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(policy.policyName).font(.headline)
                                    Text("\(policy.companyName) · \(policy.insuranceType)")
                                        .font(.caption).foregroundStyle(AppTheme.secondaryText)
                                }
                                Spacer()
                                Text(policy.premiumAmount.formatted(.number.precision(.fractionLength(0...2))) + " " + policy.currencyCode)
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.champagne)
                            }
                            HStack {
                                Label(cycleName(policy.paymentCycle), systemImage: "arrow.clockwise")
                                Spacer()
                                Text("下次扣款：\(policy.nextPaymentDate)")
                            }.font(.caption).foregroundStyle(AppTheme.secondaryText)
                            if let person = policy.insuredPerson, !person.isEmpty {
                                Text("被保險人：\(person)").font(.caption).foregroundStyle(AppTheme.secondaryText)
                            }
                            HStack {
                                Button { editing = policy } label: { Label("編輯", systemImage: "pencil") }
                                    .buttonStyle(.bordered).tint(AppTheme.champagne)
                                Button { Task { await markPaid(policy) } } label: { Label("已繳費／排下一期", systemImage: "checkmark.circle") }
                                    .buttonStyle(.bordered).tint(AppTheme.profit)
                            }.font(.caption)
                        }.padding(.vertical, 6)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { Task { await delete(policy) } } label: { Label("刪除", systemImage: "trash") }
                            Button { editing = policy } label: { Label("編輯", systemImage: "pencil") }.tint(AppTheme.champagne)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("保險管理")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(AppTheme.champagne) }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showingAdd) {
                InsuranceEditor(policy: nil) { values in await save(id: nil, values: values) }.preferredColorScheme(.dark)
            }
            .sheet(item: $editing) { policy in
                InsuranceEditor(policy: policy) { values in await save(id: policy.id, values: values) }.preferredColorScheme(.dark)
            }
            .alert("保險管理", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
        }.tint(AppTheme.champagne)
    }

    private func cycleName(_ value: String) -> String {
        ["monthly":"月繳", "quarterly":"季繳", "semiannual":"半年繳", "annual":"年繳"][value] ?? value
    }

    @MainActor private func load() async {
        loading = true
        defer { loading = false }
        do {
            policies = try await client.from("insurance_policies")
                .select("id,company_name,policy_name,insurance_type,insured_person,premium_amount,currency_code,payment_cycle,next_payment_date,coverage_amount,coverage_start,coverage_end,note")
                .eq("is_active", value: true).order("next_payment_date").execute().value
            await ReminderScheduler.refresh(client: client)
        } catch { self.error = "讀取保單失敗：\(error.localizedDescription)" }
    }

    private func save(id: UUID?, values: InsuranceFormValues) async -> Bool {
        do {
            let uid = try await client.auth.session.user.id
            let payload = InsurancePayload(user_id: uid, company_name: values.company,
                policy_name: values.name, insurance_type: values.type,
                insured_person: values.insured.isEmpty ? nil : values.insured,
                premium_amount: values.amount, currency_code: values.currency,
                payment_cycle: values.cycle, next_payment_date: Self.dateString(values.nextDate),
                coverage_amount: values.coverage, coverage_start: values.start.map(Self.dateString),
                coverage_end: values.end.map(Self.dateString), note: values.note.isEmpty ? nil : values.note)
            if let id { try await client.from("insurance_policies").update(payload).eq("id", value: id.uuidString).execute() }
            else { try await client.from("insurance_policies").insert(payload).execute() }
            await load()
            return true
        } catch { self.error = "儲存保單失敗：\(error.localizedDescription)"; return false }
    }

    @MainActor private func markPaid(_ policy: InsurancePolicy) async {
        guard let date = Self.parseDate(policy.nextPaymentDate) else { return }
        let months = ["monthly":1, "quarterly":3, "semiannual":6, "annual":12][policy.paymentCycle] ?? 12
        guard let next = Calendar.current.date(byAdding: .month, value: months, to: date) else { return }
        do {
            try await client.from("insurance_policies")
                .update(["next_payment_date": Self.dateString(next)])
                .eq("id", value: policy.id.uuidString).execute()
            await load()
        } catch { self.error = "更新下次扣款日失敗：\(error.localizedDescription)" }
    }

    @MainActor private func delete(_ policy: InsurancePolicy) async {
        do {
            try await client.from("insurance_policies").delete().eq("id", value: policy.id.uuidString).execute()
            await load()
        } catch { self.error = "刪除保單失敗：\(error.localizedDescription)" }
    }

    filefileprivate static func dateString(_ date: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    filefileprivate static func parseDate(_ value: String) -> Date? {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        return f.date(from: value)
    }
}

private struct InsuranceFormValues {
    let company: String; let name: String; let type: String; let insured: String
    let amount: Double; let currency: String; let cycle: String; let nextDate: Date
    let coverage: Double?; let start: Date?; let end: Date?; let note: String
}

private struct InsuranceEditor: View {
    let policy: InsurancePolicy?
    let onSave: (InsuranceFormValues) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var company: String
    @State private var name: String
    @State private var type: String
    @State private var insured: String
    @State private var amount: String
    @State private var currency: String
    @State private var cycle: String
    @State private var nextDate: Date
    @State private var coverage: String
    @State private var start: Date
    @State private var end: Date
    @State private var note: String
    @State private var hasStart: Bool
    @State private var hasEnd: Bool
    @State private var error: String?
    @State private var saving = false

    init(policy: InsurancePolicy?, onSave: @escaping (InsuranceFormValues) async -> Bool) {
        self.policy = policy; self.onSave = onSave
        _company = State(initialValue: policy?.companyName ?? "")
        _name = State(initialValue: policy?.policyName ?? "")
        _type = State(initialValue: policy?.insuranceType ?? "life")
        _insured = State(initialValue: policy?.insuredPerson ?? "")
        _amount = State(initialValue: policy.map { String($0.premiumAmount) } ?? "")
        _currency = State(initialValue: policy?.currencyCode ?? "TWD")
        _cycle = State(initialValue: policy?.paymentCycle ?? "annual")
        _nextDate = State(initialValue: policy.flatMap { InsuranceView.parseDate($0.nextPaymentDate) } ?? .now)
        _coverage = State(initialValue: policy?.coverageAmount.map { String($0) } ?? "")
        _start = State(initialValue: policy?.coverageStart.flatMap(InsuranceView.parseDate) ?? .now)
        _end = State(initialValue: policy?.coverageEnd.flatMap(InsuranceView.parseDate) ?? .now)
        _note = State(initialValue: policy?.note ?? "")
        _hasStart = State(initialValue: policy?.coverageStart != nil)
        _hasEnd = State(initialValue: policy?.coverageEnd != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("保單資料") {
                    TextField("保險公司", text: $company)
                    TextField("保單名稱", text: $name)
                    Picker("險種", selection: $type) {
                        Text("壽險").tag("life"); Text("醫療險").tag("medical"); Text("意外險").tag("accident")
                        Text("重大傷病").tag("critical"); Text("癌症險").tag("cancer"); Text("其他").tag("other")
                    }
                    TextField("被保險人", text: $insured)
                }
                Section("扣款設定") {
                    Picker("扣款週期", selection: $cycle) {
                        Text("月繳").tag("monthly"); Text("季繳").tag("quarterly")
                        Text("半年繳").tag("semiannual"); Text("年繳").tag("annual")
                    }
                    TextField("每次扣款金額", text: $amount).keyboardType(.decimalPad)
                    Picker("幣別", selection: $currency) {
                        Text("TWD").tag("TWD"); Text("USD").tag("USD"); Text("JPY").tag("JPY")
                    }
                    DatePicker("下次扣款日期", selection: $nextDate, displayedComponents: .date)
                    Text("系統會在扣款日前 3 天提醒；繳費後請按「已繳費／排下一期」。")
                        .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                }
                Section("保障資料（選填）") {
                    TextField("保障金額", text: $coverage).keyboardType(.decimalPad)
                    Toggle("設定保障起日", isOn: $hasStart)
                    if hasStart { DatePicker("保障起日", selection: $start, displayedComponents: .date) }
                    Toggle("設定保障迄日", isOn: $hasEnd)
                    if hasEnd { DatePicker("保障迄日", selection: $end, displayedComponents: .date) }
                    TextField("備註", text: $note, axis: .vertical).lineLimit(2...4)
                }
                if let error { Text(error).foregroundStyle(AppTheme.loss) }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle(policy == nil ? "新增保單" : "編輯保單").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "儲存中…" : "儲存") { Task { await submit() } }.disabled(saving)
                }
            }
        }.tint(AppTheme.champagne)
    }

    private func submit() async {
        let c = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty && !n.isEmpty else { error = "請輸入保險公司及保單名稱。"; return }
        guard let a = Double(amount.replacingOccurrences(of: ",", with: "")), a > 0 else { error = "請輸入有效的扣款金額。"; return }
        let cover = coverage.isEmpty ? nil : Double(coverage)
        guard coverage.isEmpty || (cover != nil && cover! >= 0) else { error = "保障金額格式不正確。"; return }
        saving = true
        let values = InsuranceFormValues(company: c, name: n, type: type, insured: insured,
            amount: a, currency: currency, cycle: cycle, nextDate: nextDate, coverage: cover,
            start: hasStart ? start : nil, end: hasEnd ? end : nil,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        let ok = await onSave(values); saving = false
        if ok { dismiss() }
    }
}

enum ReminderScheduler {
    static func refresh(client: SupabaseClient) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        let policies: [InsurancePolicy] = (try? await client.from("insurance_policies")
            .select("id,company_name,policy_name,insurance_type,insured_person,premium_amount,currency_code,payment_cycle,next_payment_date,coverage_amount,coverage_start,coverage_end,note")
            .eq("is_active", value: true).execute().value) ?? []
        let cards: [ReminderCard] = (try? await client.from("credit_cards")
            .select("id,bank_name,card_name,due_day").eq("is_active", value: true).execute().value) ?? []
        let existing = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: existing.map(\.identifier).filter { $0.hasPrefix("insurance-") || $0.hasPrefix("carddue-") })
        for p in policies {
            guard let due = InsuranceView.parseDate(p.nextPaymentDate),
                  let reminder = Calendar.current.date(byAdding: .day, value: -3, to: due) else { continue }
            await schedule(center, id: "insurance-\(p.id)", title: "保險扣款提醒",
                body: "\(p.policyName) 將於 \(p.nextPaymentDate) 扣款，金額 \(p.premiumAmount.formatted()) \(p.currencyCode)。",
                date: reminder)
        }
        for card in cards {
            guard let day = card.dueDay, let due = nextDueDate(day: day),
                  let reminder = Calendar.current.date(byAdding: .day, value: -3, to: due) else { continue }
            await schedule(center, id: "carddue-\(card.id)", title: "信用卡繳款提醒",
                body: "\(card.bankName) \(card.cardName) 預計於 \(InsuranceView.dateString(due)) 到期繳款。",
                date: reminder)
        }
    }

    private static func schedule(_ center: UNUserNotificationCenter, id: String, title: String, body: String, date: Date) async {
        let content = UNMutableNotificationContent(); content.title = title; content.body = body; content.sound = .default
        let fireDate = max(date, Date().addingTimeInterval(10))
        var parts = Calendar.current.dateComponents([.year,.month,.day], from: fireDate)
        parts.hour = 9
        parts.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private static func nextDueDate(day: Int) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        for offset in 0...1 {
            guard let month = cal.date(byAdding: .month, value: offset, to: today),
                  let range = cal.range(of: .day, in: .month, for: month),
                  let first = cal.date(from: cal.dateComponents([.year,.month], from: month)) else { continue }
            let actualDay = min(day, range.count)
            if let date = cal.date(byAdding: .day, value: actualDay - 1, to: first), date >= today { return date }
        }
        return nil
    }
}

private struct ReminderCard: Decodable {
    let id: UUID; let bankName: String; let cardName: String; let dueDay: Int?
    enum CodingKeys: String, CodingKey { case id; case bankName = "bank_name"; case cardName = "card_name"; case dueDay = "due_day" }
}
