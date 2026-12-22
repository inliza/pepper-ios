import Foundation
import Observation

@Observable
final class APIClient: Sendable {
    enum APIError: Error { case invalidResponse }
    private struct Health: Decodable { let status: String }
    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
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
