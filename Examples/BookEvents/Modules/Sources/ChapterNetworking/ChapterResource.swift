import Foundation

private let chapterSession: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    return URLSession(configuration: configuration)
}()

package func fetchChapterResource(_ url: URL) async throws -> Data {
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    request.setValue("BookEvents/1.0 (https://github.com/tixster/swift-event-bus)", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await chapterSession.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard http.statusCode == 200 else {
        throw ChapterHTTPError(status: http.statusCode, resource: url.lastPathComponent)
    }
    return data
}

private struct ChapterHTTPError: LocalizedError {
    let status: Int
    let resource: String
    var errorDescription: String? { "\(resource) returned HTTP \(status)." }
}
