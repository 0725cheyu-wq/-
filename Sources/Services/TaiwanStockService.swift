import Foundation

struct TaiwanStock: Identifiable, Equatable {
    let code: String
    let name: String
    let assetType: String
    var id: String { "\(assetType):\(code)" }
    var marketName: String {
        switch assetType {
        case "tw_stock": return "上市"
        case "tw_otc": return "上櫃"
        case "tw_emerging": return "興櫃"
        default: return "台股"
        }
    }
}

enum TaiwanStockService {
    private static let twse = "https://openapi.twse.com.tw/v1"
    private static let tpex = "https://www.tpex.org.tw/openapi/v1"

    static func fetchCatalog() async -> [TaiwanStock] {
        async let listed = fetch(url: "\(twse)/exchangeReport/STOCK_DAY_ALL", type: "tw_stock")
        async let otc = fetch(url: "\(tpex)/mopsfin_t187ap03_O", type: "tw_otc")
        async let emerging = fetch(url: "\(tpex)/mopsfin_t187ap03_R", type: "tw_emerging")
        let (listedRows, otcRows, emergingRows) = await (listed, otc, emerging)
        let all = listedRows + otcRows + emergingRows
        var unique: [String: TaiwanStock] = [:]
        for stock in all where !stock.code.isEmpty && !stock.name.isEmpty {
            unique[stock.id] = stock
        }
        return unique.values.sorted {
            if $0.assetType != $1.assetType { return $0.assetType < $1.assetType }
            return $0.code < $1.code
        }
    }

    static func fetchQuotes() async -> [String: Double] {
        async let listed = fetchQuoteRows(url: "\(twse)/exchangeReport/STOCK_DAY_ALL")
        async let otc = fetchQuoteRows(url: "\(tpex)/tpex_mainboard_daily_close_quotes")
        let (listedRows, otcRows) = await (listed, otc)
        let groups = [listedRows, otcRows]
        return groups.reduce(into: [:]) { result, rows in
            for (code, price) in rows { result[code] = price }
        }
    }

    private static func fetch(url: String, type: String) async -> [TaiwanStock] {
        guard let url = URL(string: url), let rows = await requestRows(url: url) else { return [] }
        return rows.compactMap { row in
            let code = value(in: row, keys: ["Code", "SecuritiesCompanyCode", "公司代號", "股票代號", "有價證券代號"])
            let name = value(in: row, keys: ["Name", "CompanyName", "公司名稱", "公司簡稱", "有價證券名稱"])
            guard let code, let name else { return nil }
            return TaiwanStock(code: code, name: name, assetType: type)
        }
    }

    private static func fetchQuoteRows(url: String) async -> [String: Double] {
        guard let url = URL(string: url), let rows = await requestRows(url: url) else { return [:] }
        return rows.reduce(into: [:]) { result, row in
            guard let code = value(in: row, keys: ["Code", "SecuritiesCompanyCode", "公司代號", "股票代號"]),
                  let raw = value(in: row, keys: ["ClosingPrice", "Close", "收盤", "收盤價"]),
                  let price = Double(raw.replacingOccurrences(of: ",", with: "")), price > 0 else { return }
            result[code] = price
        }
    }

    private static func requestRows(url: URL) async -> [[String: Any]]? {
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
            return rows
        } catch {
            return nil
        }
    }

    private static func value(in row: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let raw = row[key] as? String {
                let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { return clean }
            } else if let number = row[key] as? NSNumber {
                return number.stringValue
            }
        }
        return nil
    }
}
