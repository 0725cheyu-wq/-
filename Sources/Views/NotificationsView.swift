import SwiftUI
import Supabase

private struct NoticeInsurance: Decodable, Identifiable {
    let id: UUID; let name: String; let amount: Double; let currency: String; let cycle: String; let due: String
    enum CodingKeys: String, CodingKey { case id; case name = "policy_name"; case amount = "premium_amount"; case currency = "currency_code"; case cycle = "payment_cycle"; case due = "next_payment_date" }
}
private struct NoticeCard: Decodable, Identifiable {
    let id: UUID; let bank: String; let name: String; let day: Int?
    enum CodingKeys: String, CodingKey { case id; case bank = "bank_name"; case name = "card_name"; case day = "due_day" }
}
private struct ReminderItem: Identifiable {
    let id: String; let title: String; let detail: String; let dueDate: Date; let symbol: String
}

struct NotificationsView: View {
    @State private var items: [ReminderItem] = []
    @State private var loading = true
    @State private var error: String?
    @AppStorage("notifications.readIDs") private var readIDsRaw = ""
    private let client = SupabaseConfig.client
    private var readIDs: Set<String> { Set(readIDsRaw.split(separator: "|").map(String.init)) }

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    ProgressView("載入提醒…")
                } else if items.isEmpty {
                    ContentUnavailableView("目前沒有即將到期的提醒", systemImage: "envelope.open",
                        description: Text("保單及信用卡設定繳款日期後，會在到期日前 3 天列在這裡。"))
                } else {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: item.symbol).font(.title3).foregroundStyle(AppTheme.champagne)
                                .frame(width: 38, height: 38).background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(item.title).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    if !readIDs.contains(item.id) { Circle().fill(AppTheme.loss).frame(width: 7, height: 7) }
                                }
                                Text(item.detail).font(.caption).foregroundStyle(AppTheme.secondaryText)
                                Text("預計到期：\(item.dueDate.formatted(date: .numeric, time: .omitted))")
                                    .font(.caption2).foregroundStyle(AppTheme.champagne)
                            }
                        }.padding(.vertical, 5)
                        .contentShape(Rectangle())
                        .onTapGesture { markRead(item.id) }
                        .swipeActions {
                            Button("標為未讀") { markUnread(item.id) }.tint(AppTheme.champagne)
                        }
                    }
                }
                Section {
                    Text("提醒會在到期日前 3 天透過 iPhone 本機通知發送。請在 iPhone「設定」允許本 App 通知；信用卡提醒依卡片設定的繳款日計算。")
                        .font(.footnote).foregroundStyle(AppTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden).background(AppTheme.background)
            .navigationTitle("通知中心")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("全部已讀") { items.forEach { markRead($0.id) } }.font(.caption)
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .alert("通知中心", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
        }.tint(AppTheme.champagne)
    }

    private func markRead(_ id: String) {
        var values = readIDs; values.insert(id); readIDsRaw = values.joined(separator: "|")
    }
    private func markUnread(_ id: String) {
        var values = readIDs; values.remove(id); readIDsRaw = values.joined(separator: "|")
    }

    @MainActor private func load() async {
        loading = true; defer { loading = false }
        do {
            async let insurance: [NoticeInsurance] = client.from("insurance_policies")
                .select("id,policy_name,premium_amount,currency_code,payment_cycle,next_payment_date")
                .eq("is_active", value: true).execute().value
            async let cards: [NoticeCard] = client.from("credit_cards")
                .select("id,bank_name,card_name,due_day").eq("is_active", value: true).execute().value
            let (policies, cardRows) = try await (insurance, cards)
            var result: [ReminderItem] = []
            let today = Calendar.current.startOfDay(for: .now)
            for p in policies {
                guard let due = parse(p.due), let reminder = Calendar.current.date(byAdding: .day, value: -3, to: due),
                      due >= today, due <= Calendar.current.date(byAdding: .day, value: 90, to: today)! else { continue }
                result.append(ReminderItem(id: "insurance-\(p.id)", title: "保險扣款｜\(p.name)",
                    detail: "\(p.amount.formatted()) \(p.currency) · \(cycleName(p.cycle))",
                    dueDate: due, symbol: "shield"))
                _ = reminder
            }
            for c in cardRows {
                guard let day = c.day, let due = nextDue(day: day), due >= today,
                      due <= Calendar.current.date(byAdding: .day, value: 90, to: today)! else { continue }
                result.append(ReminderItem(id: "carddue-\(c.id)", title: "信用卡繳款｜\(c.bank) \(c.name)",
                    detail: "設定繳款日每月 \(day) 日 · 請確認本期帳單金額",
                    dueDate: due, symbol: "creditcard"))
            }
            items = result.sorted { $0.dueDate < $1.dueDate }
            await ReminderScheduler.refresh(client: client)
        } catch { self.error = "讀取通知失敗：\(error.localizedDescription)" }
    }

    private func parse(_ value: String) -> Date? {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        return f.date(from: value)
    }
    private func cycleName(_ value: String) -> String {
        ["monthly":"月繳","quarterly":"季繳","semiannual":"半年繳","annual":"年繳"][value] ?? value
    }
    private func nextDue(day: Int) -> Date? {
        let cal = Calendar.current; let today = cal.startOfDay(for: .now)
        for offset in 0...2 {
            guard let month = cal.date(byAdding: .month, value: offset, to: today),
                  let range = cal.range(of: .day, in: .month, for: month),
                  let first = cal.date(from: cal.dateComponents([.year,.month], from: month)) else { continue }
            if let date = cal.date(byAdding: .day, value: min(day, range.count) - 1, to: first), date >= today { return date }
        }
        return nil
    }
}
