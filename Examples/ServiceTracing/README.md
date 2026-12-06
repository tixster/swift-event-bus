# Service Tracing

Place an order from a SwiftUI app on macOS or an iOS Simulator. Two Hummingbird services receive and process the order, and each process has its own EventBus. The app shows the full call chain, the time spent in each span, and the end-to-end elapsed time.

```mermaid
flowchart LR
    App["SwiftUI app<br/>order.requested"]
    Orders["Orders<br/>order.placed"]
    Billing["Billing<br/>order.placed → payment.authorized"]
    App -->|"POST /orders"| Orders
    Orders -->|"POST /events/order-placed"| Billing
```

## Run the services

Use Swift 6.4 or later. From the repository root, build the example and start Billing and Orders in separate terminals on the same Mac.

```sh
swift build --package-path Examples/ServiceTracing
```

```sh
swift run --package-path Examples/ServiceTracing --skip-build ServiceTracing billing
```

```sh
swift run --package-path Examples/ServiceTracing --skip-build ServiceTracing orders
```

Billing listens on `127.0.0.1:8081` and Orders listens on `127.0.0.1:8080`. Both services expose `GET /health/live`, validate incoming requests, limit JSON bodies to 4 KiB, and use Swift Log for HTTP requests and background events. On `SIGTERM` or `SIGINT`, Hummingbird stops accepting requests. The workers then drain their queues before the trace exporters shut down.

Check that both listeners return HTTP `200 OK` before submitting an order.

```sh
curl -i --fail http://127.0.0.1:8081/health/live
curl -i --fail http://127.0.0.1:8080/health/live
```

| Variable | Applies to | Default |
| --- | --- | --- |
| `SERVICE_HOST` | Both services | `127.0.0.1` |
| `SERVICE_PORT` | Both services | Orders uses `8080`, Billing uses `8081` |
| `BILLING_URL` | Orders | `http://127.0.0.1:8081/events/order-placed` |
| `LOG_LEVEL` | Both services | `info` |

The client uses the default loopback ports. Each process retains its latest 512 spans in memory. The services expose them via `GET /traces/{traceID}` when bound to loopback. Event delivery uses bounded, in-memory subscriptions. A service restart can lose queued events.

## Server code

- [OrderProcessing](Sources/OrderProcessing) validates order IDs, publishes `order.placed`, and authorizes payments through an injected function before publishing `payment.authorized`. This target depends on EventBus.
- [HTTPRoutes.swift](Sources/ServiceTracing/HTTPRoutes.swift) defines the Hummingbird routes, decodes JSON and event headers, and maps processing errors to HTTP statuses.
- [EventConsumers.swift](Sources/ServiceTracing/EventConsumers.swift) forwards events to Billing over HTTP and drains EventBus subscriptions at shutdown. [ServiceTracing.swift](Sources/ServiceTracing/ServiceTracing.swift) wires up the server, tracing, and the simulated payment provider.

## Run the app

Open [ServiceTracingClient.xcodeproj](Client/ServiceTracingClient.xcodeproj) in Xcode 27.2 or later. Run the `ServiceTracingClient` scheme on **My Mac** (macOS 14+) or an **iPhone simulator** (iOS 17+). The simulator connects to the services through the Mac's loopback address.

Click or tap **Place Order**. HTTP `202 Accepted` means Orders has queued the event. The app then waits for Billing to process `payment.authorized` and loads the finished spans from both services. Open **Trace details** and copy the **Trace ID** to find the same trace in the service terminals and the Xcode console.

## Run without the app

Send an order with a new W3C trace ID so you can query both services for the same run. The example uses `openssl` to generate the identifiers.

```sh
trace_id=$(openssl rand -hex 16)
parent_span_id=$(openssl rand -hex 8)

curl -i --fail-with-body http://127.0.0.1:8080/orders \
  -H 'Content-Type: application/json' \
  -H "traceparent: 00-${trace_id}-${parent_span_id}-01" \
  --data '{"orderID":"order-123"}'
```

Expect HTTP `202 Accepted` from Orders. After the Billing terminal prints the `event.consume payment.authorized` span, fetch the completed spans from both processes in the same shell.

```sh
curl -fsS "http://127.0.0.1:8080/traces/${trace_id}"
printf '\n'
curl -fsS "http://127.0.0.1:8081/traces/${trace_id}"
printf '\n'
```

Each endpoint returns a JSON array. Match the Orders HTTP client span's `id` to the Billing HTTP server span's `parentID`. Both use the same `traceID`. The final span has `operation` set to `event.consume` and `eventName` set to `payment.authorized`. For each span, subtract `startedAt` from `endedAt` to get seconds.

### Summarize the trace in the terminal

After the payment handler finishes, use `jq` and the same `trace_id` to print a line for each span in start order. The last column is the span duration in milliseconds.

```sh
{
  curl -fsS "http://127.0.0.1:8080/traces/${trace_id}"
  printf '\n'
  curl -fsS "http://127.0.0.1:8081/traces/${trace_id}"
} | jq -rs 'add | sort_by(.startedAt)[] |
  [.service, .operation, (.eventName // "-"), (((.endedAt - .startedAt) * 1000) | round)] | @tsv'
```

Look for the Billing `event.consume` row for `order.placed` to find the time spent authorizing payment. The later `payment.authorized` row records handling of the resulting event.

## Follow the trace

The app groups the trace by process. Each event shows its publish and handler durations. Each HTTP transition shows the route, the caller's round-trip time, and the server's handling time. A process's start offset is relative to the first span. Open **Trace details** for the individual spans in parent order.

The end-to-end value spans the first start to the latest finish, including the asynchronous wait in Billing. The round trip includes the server span, and an event handler can include a round trip. Billing simulates a 120 ms wait for a payment provider.

The terminals show `duration_ms`, `trace_id`, `span_id`, `parent_span_id`, and `event_id` for completed spans.

```text
App      event.publish  order.requested
└─ App      event.consume  order.requested
   └─ App      POST /orders
      └─ orders   POST /orders
         └─ orders   event.publish  order.placed
            └─ orders   event.consume  order.placed
               └─ orders   POST /events/order-placed
                  └─ billing  POST /events/order-placed
                     └─ billing  event.publish  order.placed
                        └─ billing  event.consume  order.placed
                           └─ billing  event.publish  payment.authorized
                              └─ billing  event.consume  payment.authorized
```

Both HTTP hops send `{"orderID":"order-123"}` as the body. The sender reads event IDs from the `EventEnvelope` and injects the HTTP client span as W3C `traceparent`. Hummingbird's tracing middleware extracts the parent and starts the server span. EventBus uses the active server span for local publication.

- Orders creates a new `order.placed` envelope, carries over the correlation ID from `X-Correlation-ID`, and uses the app event ID from `X-Event-ID` as its cause. A request without event headers starts a new event correlation. A request without `traceparent` also starts a new trace.
- Billing republishes the same `order.placed` event with the envelope IDs received in `X-Event-ID`, `X-Correlation-ID`, and optional `X-Causation-ID`. When its handler publishes `payment.authorized`, EventBus inherits the correlation ID and sets the causation ID to the `order.placed` event ID. Billing prints both IDs when it authorizes the payment.

## Diagnose a request

| What you see | What to check |
| --- | --- |
| `400 Bad Request` | Send a JSON object with a nonempty `orderID` of at most 128 UTF-8 bytes. A direct request to Billing also needs valid UUIDs in `X-Event-ID` and `X-Correlation-ID`. |
| `413 Payload Too Large` | The request body exceeds 4 KiB. |
| `503 Service Unavailable` | The receiving event could not be queued. Confirm the service is running and retry after the consumer has drained its buffer. |
| The app times out waiting for a trace | Check both health endpoints on the default ports. If Orders already returned `202`, look for `Failed to forward order.placed` in Orders or `Failed to process order.placed` in Billing. |
| `GET /traces/{traceID}` returns `[]` | Query after spans end, use the exact trace ID, and check whether newer spans have displaced the trace from the local store. |

To exercise validation, submit an empty order ID. Expect HTTP `400 Bad Request`. The route rejects the input before publishing `order.placed`.

```sh
curl -i http://127.0.0.1:8080/orders \
  -H 'Content-Type: application/json' \
  --data '{"orderID":""}'
```
