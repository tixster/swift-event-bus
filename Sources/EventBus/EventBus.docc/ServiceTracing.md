# Trace an order across services

Follow EventBus publications and HTTP calls in one OpenTelemetry trace.

## Overview

The Service Tracing example runs a SwiftUI client on macOS or in an iOS Simulator and starts two Hummingbird processes named Orders and Billing. Each process owns an ``EventBus/EventBus``. The example sets the `OpenTelemetrySDK` SwiftPM trait and configures a tracer provider in each process. Start both services and submit an order from the app or curl. [Service Tracing setup and source code](https://github.com/tixster/swift-event-bus/blob/main/Examples/ServiceTracing/README.md)

## Follow the order

1. The client publishes `order.requested`. Its handler sends `POST /orders`.
2. Orders accepts the request, creates an `order.placed` envelope, and publishes it to its local bus. An Orders subscriber forwards the event to Billing with `POST /events/order-placed`.
3. Billing rebuilds the envelope from the request body and headers and publishes it to its own bus. Its subscriber waits for the simulated payment provider and then publishes `payment.authorized`.

The Hummingbird routes decode HTTP requests and map failures to status codes. The `OrderProcessing` target validates order IDs and publishes events. Background subscribers forward events and drain their queues on shutdown.

## Follow the context

Each HTTP body carries the order ID. The sender reads event identifiers from the ``EventEnvelope`` and sends them in HTTP headers. Orders preserves the client's correlation ID and uses the client event ID as the cause of `order.placed`. Billing carries those identifiers into its local envelope. When the Billing handler publishes `payment.authorized`, ``EventContext`` supplies the correlation ID and the ID of the event being handled.

The HTTP client injects `traceparent` from its client span. Hummingbird's tracing middleware extracts that parent and starts a server span. EventBus links the publish span to the active server span, and the consuming subscriber continues from the publish span. All these spans share a trace ID. Follow the parent span IDs to reconstruct the call chain.

### Verify the handoff from Orders to Billing

1. Place an order, open **Trace details**, and copy the **Trace ID**.
2. In the Orders terminal, find the `POST /events/order-placed` line whose `trace_id` matches. Copy its `span_id`.
3. In the Billing terminal, find the server span for the same route and trace. Its `parent_span_id` matches the Orders span ID.
4. Find Billing's `event.consume` line for `payment.authorized` using the same trace ID. That span confirms that the accepted request reached the final handler.

## Read the timings

In the app, **Flow** groups spans by process. Event rows show publication and handler durations. HTTP transitions show the caller's round trip and the server's handling time. The round trip includes time on the server, and a handler can include an HTTP call. **End-to-end** measures from the first span's start to the latest finish and includes the wait for Billing.

Open **Trace details** to copy the trace ID and see span start offsets and durations. The service terminals print the same trace ID alongside each span ID, parent span ID, and duration in milliseconds. HTTP `202 Accepted` indicates an event was queued. The `payment.authorized` handler marks completion of this example.

The trace describes one order. EventBus metrics aggregate activity such as publications and drops across orders. See <doc:Observability> for the available counters and backend setup.
