import Foundation
import Combine
import Supabase

@MainActor
final class AuthManager: ObservableObject {
    @Published var isAuthenticated = false
    @Published var isLoading = true
    @Published var isBusy = false
    @Published var statusMessage: String?
    @Published var errorMessage: String?

    init() {
        Task {
            await restoreSession()
        }
    }

    func restoreSession() async {
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await SupabaseConfig.client.auth.session
            isAuthenticated = true
        } catch {
            isAuthenticated = false
        }
    }

    func signIn(email: String, password: String) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }
        do {
            _ = try await SupabaseConfig.client.auth.signIn(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            isAuthenticated = true
        } catch {
            errorMessage = "登入失敗：\(error.localizedDescription)"
        }
    }

    func signUp(email: String, password: String) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }
        do {
            let response = try await SupabaseConfig.client.auth.signUp(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password,
                redirectTo: URL(string: "com.cheyu.PersonalFinanceApp://login-callback")!
            )
            if response.session != nil {
                isAuthenticated = true
            } else {
                statusMessage = "註冊成功！請到電子郵件收取驗證信，完成驗證後再登入。"
            }
        } catch {
            errorMessage = "註冊失敗：\(error.localizedDescription)"
        }
    }

    func handleAuthCallback(_ url: URL) async {
        do {
            _ = try await SupabaseConfig.client.auth.session(from: url)
            isAuthenticated = true
            statusMessage = nil
            errorMessage = nil
        } catch {
            errorMessage = "驗證連結處理失敗：\\(error.localizedDescription)"
        }
    }

    func signOut() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await SupabaseConfig.client.auth.signOut()
            isAuthenticated = false
            statusMessage = nil
            errorMessage = nil
        } catch {
            errorMessage = "登出失敗：\(error.localizedDescription)"
        }
    }
}
