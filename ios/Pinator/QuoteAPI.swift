import Foundation

enum PinatorError: LocalizedError {
    case badURL
    case network
    case server(String)

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "Адрес сервера записан с ошибкой."
        case .network:
            return "Нет соединения с сервером."
        case .server(let message):
            return message
        }
    }
}

struct QuoteAPI: Sendable {
    var baseURL: String

    func sync(date: String) async throws -> SyncPayload {
        let url = try makeURL(path: "/api/v1/sync", query: [URLQueryItem(name: "date", value: date)])
        let data = try await send(URLRequest(url: url))
        do {
            return try JSONDecoder().decode(SyncPayload.self, from: data)
        } catch {
            throw PinatorError.server("Сервер прислал непонятный ответ.")
        }
    }

    func submit(text: String, author: String?) async throws {
        try await post(path: "/api/v1/submissions", body: SubmissionBody(text: text, author: author))
    }

    func report(quoteID: Int, reason: String) async throws {
        try await post(path: "/api/v1/reports", body: ReportBody(quoteID: quoteID, reason: reason))
    }

    func supportInfo() async throws -> SupportInfo {
        let data = try await send(URLRequest(url: try makeURL(path: "/api/v1/support")))
        do {
            return try JSONDecoder().decode(SupportInfo.self, from: data)
        } catch {
            throw PinatorError.server("Сервер прислал непонятный ответ.")
        }
    }

    private func post<Body: Encodable>(path: String, body: Body) async throws {
        var request = URLRequest(url: try makeURL(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw PinatorError.network }
            guard (200 ..< 300).contains(http.statusCode) else {
                if let detail = try? JSONDecoder().decode(DetailBody.self, from: data), !detail.detail.isEmpty {
                    throw PinatorError.server(detail.detail)
                }
                throw PinatorError.server("Сервер ответил с ошибкой \(http.statusCode).")
            }
            return data
        } catch let error as PinatorError {
            throw error
        } catch {
            throw PinatorError.network
        }
    }

    private func makeURL(path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(string: baseURL + path) else { throw PinatorError.badURL }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else { throw PinatorError.badURL }
        return url
    }
}

private struct SubmissionBody: Encodable {
    var text: String
    var author: String?
}

private struct ReportBody: Encodable {
    var quoteID: Int
    var reason: String

    enum CodingKeys: String, CodingKey {
        case quoteID = "quote_id"
        case reason
    }
}

private struct DetailBody: Decodable {
    var detail: String
}
