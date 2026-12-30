#if os(iOS)
import Foundation
import GoogleSignIn

struct Change: Codable {
    var action: String
    var id: String
    var url: String?
    var title: String?
    var status: Stage?
    var createdAt: Double?

    static func create(_ article: Article) -> Self {
        Change(action: "create", id: article.id, url: article.url, title: article.title, createdAt: article.createdAt)
    }
}

struct Reply: Decodable {
    var items: [Article]?
    var duplicate: Bool?
    var error: String?
}

enum SyncIssue: Error {
    case login, unavailable, invalid(String)
}

@MainActor
enum Sync {
    static var endpoint: URL? {
        guard let host = Bundle.main.object(forInfoDictionaryKey: "ReadLaterHost") as? String,
              !host.isEmpty, let url = URL(string: "https://\(host)/api/library"),
              url.host == host else { return nil }
        return url
    }

    static var client: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              id.hasSuffix(".apps.googleusercontent.com") else { return nil }
        return id
    }

    static func token(for scope: String) async throws -> String {
        let google = GIDSignIn.sharedInstance
        guard let client else { throw SyncIssue.unavailable }
        google.configuration = GIDConfiguration(clientID: client)
        let session: GIDGoogleUser
        if let current = google.currentUser { session = current }
        else {
            guard google.hasPreviousSignIn() else { throw SyncIssue.login }
            session = try await google.restorePreviousSignIn()
        }
        let refreshed = try await session.refreshTokensIfNeeded()
        guard refreshed.userID == scope, let token = refreshed.idToken?.tokenString else { throw SyncIssue.login }
        return token
    }

    static func request(_ token: String, _ change: Change? = nil) async throws -> Reply {
        guard let endpoint else { throw SyncIssue.unavailable }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let change {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(change)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { throw SyncIssue.unavailable }
        if http.statusCode == 401 { throw SyncIssue.login }
        let result = try JSONDecoder().decode(Reply.self, from: data)
        if http.statusCode == 400 || http.statusCode == 409 {
            throw SyncIssue.invalid(result.error ?? "Check this link.")
        }
        guard http.statusCode == 200 else { throw SyncIssue.unavailable }
        return result
    }
}
#endif
