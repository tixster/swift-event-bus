import Foundation
import ServiceTracingSupport

struct ServiceConfiguration {
    let host: String
    let port: Int

    var exposesTraces: Bool {
        ["127.0.0.1", "::1", "localhost"].contains(host)
    }

    init(defaultPort: Int, environment: [String: String]) throws {
        host = environment["SERVICE_HOST"] ?? "127.0.0.1"
        guard let port = Int(environment["SERVICE_PORT"] ?? String(defaultPort)), (1...65535).contains(port) else {
            throw ServiceConfigurationError.invalidPort
        }
        self.port = port
    }

    static func billingURL(environment: [String: String]) throws -> URL {
        let defaultURL = "http://127.0.0.1:\(billingPort)\(billingEventPath)"
        guard let url = URL(string: environment["BILLING_URL"] ?? defaultURL),
            let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil
        else {
            throw ServiceConfigurationError.invalidBillingURL
        }
        return url
    }
}

enum ServiceConfigurationError: LocalizedError {
    case invalidCommand
    case invalidPort
    case invalidBillingURL

    var errorDescription: String? {
        switch self {
        case .invalidCommand: "Usage: ServiceTracing <orders|billing>"
        case .invalidPort: "SERVICE_PORT must be an integer between 1 and 65535."
        case .invalidBillingURL: "BILLING_URL must be a valid HTTP or HTTPS endpoint."
        }
    }
}
