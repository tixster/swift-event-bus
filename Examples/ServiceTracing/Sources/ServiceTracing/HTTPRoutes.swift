import EventBus
import Foundation
import Hummingbird
import OrderProcessing
import ServiceTracingSupport

let billingEventPath = "/events/order-placed"

func registerOrdersRoutes(on router: Router<ServiceRequestContext>, service: OrdersService) {
    eventRoutes(on: router).post("/orders") { request, context -> HTTPResponse.Status in
        let input = try await request.decode(as: OrderRequest.self, context: context)
        let headers = eventHeaders(in: request)
        try service.placeOrder(
            input.orderID,
            correlationID: headers["x-correlation-id"].flatMap(UUID.init(uuidString:)),
            causationID: headers["x-event-id"].flatMap(UUID.init(uuidString:))
        )
        return .accepted
    }
}

func registerBillingRoutes(on router: Router<ServiceRequestContext>, service: BillingService) {
    eventRoutes(on: router).post(RouterPath(billingEventPath)) { request, context -> HTTPResponse.Status in
        let payload = try await request.decode(as: OrderPlaced.self, context: context)
        let headers = eventHeaders(in: request)
        guard let eventID = headers["x-event-id"].flatMap(UUID.init(uuidString:)),
            let correlationID = headers["x-correlation-id"].flatMap(UUID.init(uuidString:))
        else {
            throw HTTPError(.badRequest, message: "Expected event and correlation IDs")
        }
        try service.receive(
            EventEnvelope(
                id: eventID,
                correlationID: correlationID,
                causationID: headers["x-causation-id"].flatMap(UUID.init(uuidString:)),
                payload: payload
            )
        )
        return .accepted
    }
}

struct ServiceRequestContext: RequestContext {
    var coreContext: CoreRequestContextStorage
    let maxUploadSize = 4 * 1024

    init(source: Source) {
        coreContext = .init(source: source)
    }
}

func makeRouter(exposesTraces: Bool, store: TraceStore) -> Router<ServiceRequestContext> {
    let router = Router(context: ServiceRequestContext.self)
    router.get("/health/live") { _, _ in HTTPResponse.Status.ok }
    if exposesTraces {
        router.get("/traces/{traceID}") { _, context -> [TraceSpan] in
            let traceID = try context.parameters.require("traceID")
            return store.spans(for: traceID)
        }
    }
    return router
}

private func eventRoutes(on router: Router<ServiceRequestContext>) -> RouterGroup<ServiceRequestContext> {
    router.group()
        .add(middleware: LogRequestsMiddleware(.info))
        .add(middleware: TracingMiddleware())
        .add(middleware: OrderErrorMiddleware())
}

private struct OrderErrorMiddleware: RouterMiddleware {
    func handle(
        _ request: Request,
        context: ServiceRequestContext,
        next: (Request, ServiceRequestContext) async throws -> Response
    ) async throws -> Response {
        do {
            return try await next(request, context)
        } catch let error as OrderProcessingError {
            let status: HTTPResponse.Status =
                switch error {
                case .invalidOrderID: .badRequest
                case .queueUnavailable: .serviceUnavailable
                }
            throw HTTPError(status, message: error.localizedDescription)
        }
    }
}

private func eventHeaders(in request: Request) -> [String: String] {
    Dictionary(request.headers.map { ($0.name.canonicalName, $0.value) }, uniquingKeysWith: { first, _ in first })
}
