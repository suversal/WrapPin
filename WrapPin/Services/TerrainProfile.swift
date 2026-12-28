import Foundation

struct TerrainProfile {
    let values: [Double]

    init(data: Data, count: Int) throws {
        struct Response: Decodable { let elevation: [Double] }
        let results = try JSONDecoder().decode(Response.self, from: data).elevation
        guard count > 0, results.count == count, results.allSatisfy({ (-500...9000).contains($0) })
        else { throw URLError(.cannotParseResponse) }
        values = results
    }

    func elevation(at progress: Double) -> Double {
        let position = min(1, max(0, progress)) * Double(values.count - 1)
        let i = Int(position)
        let next = min(i + 1, values.count - 1)
        return values[i] + (position - Double(i)) * (values[next] - values[i])
    }

    static func fetch(_ coordinates: [SimulationCoordinates]) async throws -> Self {
        guard (1...24).contains(coordinates.count) else { throw URLError(.badURL) }
        func format(_ values: [Double]) -> String {
            values.map { String(format: "%.5f", locale: Locale(identifier: "en_US_POSIX"), $0) }.joined(separator: ",")
        }
        var url = URLComponents(string: "https://api.open-meteo.com/v1/elevation")!
        url.queryItems = [
            URLQueryItem(name: "latitude", value: format(coordinates.map(\.latitude))),
            URLQueryItem(name: "longitude", value: format(coordinates.map(\.longitude)))
        ]
        guard let endpoint = url.url else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 10
        config.urlCache = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(from: endpoint)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Self(data: data, count: coordinates.count)
    }
}
