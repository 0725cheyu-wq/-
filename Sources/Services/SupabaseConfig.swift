import Foundation
import Supabase

/// Supabase connection settings.
///
/// The publishable key is intended for use in client applications.
/// Keep all authorization rules in Supabase Row Level Security (RLS);
/// never place a secret or service_role key in this app.
enum SupabaseConfig {
    static let client = SupabaseClient(
        supabaseURL: URL(string: "https://qrtfolohuwnhsyakccuq.supabase.co")!,
        supabaseKey: "sb_publishable_yBy_LK1fk6cKu-exXN1now_BcOtpD8j"
    )
}
