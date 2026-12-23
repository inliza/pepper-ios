import Foundation
import Observation

@Observable
final class APIClient: Sendable {
    enum APIError: Error { case invalidResponse, unauthorized, storage, conflict }
    private struct Health: Decodable { let status: String }
    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    struct Pair: Decodable, Sendable {
        let access_token: String
        let refresh_token: String
        let expires_in: TimeInterval
    }

    private func post(_ route: String, body: [String: String]) async throws -> Data {
        var request = URLRequest(url: baseURL.appending(path: "auth").appending(path: route), timeoutInterval: 12)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw APIError.invalidResponse }
        return data
    }

    func exchange(_ route: String, body: [String: String]) async throws -> Pair {
        let data = try await post(route, body: body)
        return try JSONDecoder().decode(Pair.self, from: data)
    }

    func revoke(_ token: String) async throws {
        _ = try await post("logout", body: ["refresh_token": token])
    }

    func finance(_ path: String, bearer: String, body: [String:String]? = nil, method: String = "POST") async throws -> Data {
        try await financeData(path, bearer: bearer, payload: body.map { try JSONEncoder().encode($0) }, method: method)
    }

    func financeData(_ path: String, bearer: String, payload: Data?, method: String) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL.appending(path: "finance", directoryHint: .isDirectory)) else { throw APIError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: path == "agent/messages" ? 90 : 15)
        request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        if method == "DELETE" { request.httpMethod = method }
        if let payload {
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = payload
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 401 { throw APIError.unauthorized }
        if http.statusCode == 409 { throw APIError.conflict }
        guard (200..<300).contains(http.statusCode) else { throw APIError.invalidResponse }
        return data
    }

    func checkHealth() async throws {
        let request = URLRequest(url: baseURL.appending(path: "health"), timeoutInterval: 5)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              try JSONDecoder().decode(Health.self, from: data).status == "ok" else {
            throw APIError.invalidResponse
        }
    }
}
