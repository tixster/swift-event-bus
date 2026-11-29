import EventBus
import Foundation
import Hummingbird
import Logging
import OrderProcessing
import ServiceTracingSupport

@main
struct ServiceTracing {
    enum Service: String {
        case orders
        case billing
    }

    static func main() async {
        do {
            try await run()
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func run() async throws {
        guard CommandLine.arguments.count == 2, let service = Service(rawValue: CommandLine.arguments[1]) else {
            throw ServiceConfigurationError.invalidCommand
        }

        let environment = ProcessInfo.processInfo.environment
        let defaultPort = service == .orders ? ordersPort : billingPort
        let configuration = try ServiceConfiguration(
            defaultPort: defaultPort,
            environment: environment
        )
        var logger = Logger(label: service.rawValue)
        logger.logLevel = environment["LOG_LEVEL"].flatMap(Logger.Level.init(rawValue:)) ?? .info

        let store = TraceStore()
        let provider = configureTracing(serviceName: service.rawValue, store: store)
        defer { provider.shutdown() }
        let bus = EventBus(
            configuration: .init(defaultBufferingPolicy: .bufferingOldest(64)),
            instrumentation: [.tracing]
        )
        defer { bus.shutdown() }

        let router = makeRouter(exposesTraces: configuration.exposesTraces, store: store)
        let applicationConfiguration = ApplicationConfiguration(
            address: .hostname(configuration.host, port: configuration.port),
            serverName: service.rawValue
        )
        func serve() async throws {
            try await Application(
                router: router,
                configuration: applicationConfiguration,
                logger: logger
            )
            .runService()
        }

        switch service {
        case .orders:
            let orders = OrdersService(publisher: bus)
            registerOrdersRoutes(on: router, service: orders)
            let billingURL = try ServiceConfiguration.billingURL(environment: environment)
            try await withOrderForwarder(
                subscriber: bus,
                billingURL: billingURL,
                logger: logger,
                serving: serve
            )
        case .billing:
            let billing = BillingService(publisher: bus) { _ in
                // Simulate time spent waiting for a payment provider in the demo.
                try await Task.sleep(for: .milliseconds(120))
            }
            registerBillingRoutes(on: router, service: billing)
            try await withBillingConsumers(subscriber: bus, service: billing, logger: logger, serving: serve)
        }
    }
}
