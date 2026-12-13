import SwiftUI

struct ContentView: View {
    let onSignOut: () -> Void

    init(onSignOut: @escaping () -> Void = {}) {
        self.onSignOut = onSignOut
    }

    var body: some View {
        TabView {
            OverviewView()
                .tabItem {
                    Label("總覽", systemImage: "square.grid.2x2")
                }

            PlaceholderTabView(title: "收支", symbol: "arrow.left.arrow.right",
                               message: "下一階段建立每日交易與分類預算。")
                .tabItem {
                    Label("收支", systemImage: "list.bullet.rectangle")
                }

            PlaceholderTabView(title: "投資", symbol: "chart.line.uptrend.xyaxis",
                               message: "下一階段建立台股、美股、ETF 與加密貨幣持倉。")
                .tabItem {
                    Label("投資", systemImage: "chart.line.uptrend.xyaxis")
                }

            PlaceholderTabView(title: "信用卡", symbol: "creditcard",
                               message: "下一階段建立多張信用卡、帳單與部分繳款管理。")
                .tabItem {
                    Label("信用卡", systemImage: "creditcard")
                }

            SettingsView(onSignOut: onSignOut)
                .tabItem {
                    Label("設定", systemImage: "gearshape")
                }
        }
        .tint(AppTheme.champagne)
    }
}

private struct OverviewView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("總資產")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text("尚未建立資料")
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("完成資產資料設定後，這裡會顯示你的財務概況。")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))

                    Text("資產分類")
                        .font(.headline)
                        .foregroundStyle(AppTheme.champagne)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        AssetSummaryCard(title: "現金", symbol: "banknote")
                        AssetSummaryCard(title: "股票及 ETF", symbol: "chart.line.uptrend.xyaxis")
                        AssetSummaryCard(title: "加密貨幣", symbol: "bitcoinsign.circle")
                        AssetSummaryCard(title: "保險", symbol: "shield")
                        AssetSummaryCard(title: "其他資產", symbol: "square.stack.3d.up")
                        AssetSummaryCard(title: "信用卡負債", symbol: "creditcard", isLiability: true)
                    }

                    Text("收支概況")
                        .font(.headline)
                        .foregroundStyle(AppTheme.champagne)

                    VStack(spacing: 14) {
                        SummaryRow(title: "本月收入", value: "尚無資料", color: AppTheme.profit)
                        SummaryRow(title: "本月支出", value: "尚無資料", color: AppTheme.loss)
                        SummaryRow(title: "本月結餘", value: "尚無資料", color: .white)
                    }
                    .padding(18)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))

                    Text("目前畫面為初始介面，尚未連接資料庫或行情服務。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding()
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("財務總覽")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}

private struct AssetSummaryCard: View {
    let title: String
    let symbol: String
    var isLiability = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isLiability ? AppTheme.loss : AppTheme.champagne)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
            Text("尚無資料")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
        .padding(16)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct SummaryRow: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(AppTheme.secondaryText)
            Spacer()
            Text(value)
                .foregroundStyle(color)
                .fontWeight(.medium)
        }
    }
}

private struct PlaceholderTabView: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 42))
                    .foregroundStyle(AppTheme.champagne)
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(.horizontal, 28)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle(title)
        }
    }
}

#Preview {
    ContentView()
}
