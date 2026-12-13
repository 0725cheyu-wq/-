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

struct SettingsView: View {
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 44))
                    .foregroundStyle(AppTheme.champagne)
                Text("帳號設定")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                Button(role: .destructive, action: onSignOut) {
                    Label("登出帳號", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity)
                        .padding(14)
                }
                .buttonStyle(.bordered)
                .tint(AppTheme.loss)
                .padding(.horizontal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("設定")
        }
    }
}
