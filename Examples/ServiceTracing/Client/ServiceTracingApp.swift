import ServiceTracingSupport
import SwiftUI

@main
struct ServiceTracingApp: App {
    private static let traceStore: TraceStore = {
        let store = TraceStore()
        #if os(macOS)
            _ = configureTracing(serviceName: "macOS", store: store)
        #else
            _ = configureTracing(serviceName: "iOS", store: store)
        #endif
        return store
    }()

    var body: some Scene {
        #if os(macOS)
            Window("Service Tracing", id: "trace") {
                OrderView(store: Self.traceStore)
                    .frame(minWidth: 360, minHeight: 320)
            }
            .defaultSize(width: 620, height: 690)
        #else
            WindowGroup("Service Tracing") {
                NavigationStack {
                    OrderView(store: Self.traceStore)
                        .navigationTitle("Service Tracing")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        #endif
    }
}

private struct OrderView: View {
    let store: TraceStore

    @State private var orderID = "order-123"
    @State private var submittedOrderID: String?
    @State private var isSending = false
    @State private var traceID: String?
    @State private var failure: String?
    @State private var spans: [TraceSpan] = []

    var body: some View {
        Form {
            Section("New order") {
                TextField("Order ID", text: $orderID)
                    .disabled(isSending)
                Button("Place Order", action: submit)
                    .disabled(orderID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            }

            if let first = spans.first, let end = spans.map(\.endedAt).max(), let submittedOrderID, let traceID {
                Section("Result") {
                    Label("Payment authorized", systemImage: "checkmark.circle")
                    LabeledContent("Order", value: submittedOrderID)
                    LabeledContent("End-to-end", value: traceMilliseconds((end - first.startedAt) * 1_000))
                }
                Section("Flow") {
                    TraceFlowView(spans: spans)
                }
                Section {
                    TraceDetailsView(traceID: traceID, spans: spans)
                }
            } else {
                Section("Trace") {
                    if isSending {
                        ProgressView(traceID == nil ? "Sending to Orders…" : "Waiting for Billing…")
                    } else if let failure {
                        Label(failure, systemImage: "exclamationmark.circle")
                    } else {
                        Text("Place an order to see how it moves through the services.")
                    }
                    if let traceID {
                        LabeledContent("Trace ID") {
                            Text(traceID)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func submit() {
        let input = orderID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !isSending else { return }
        isSending = true
        submittedOrderID = input
        traceID = nil
        failure = nil
        spans = []
        Task {
            defer { isSending = false }
            do {
                let id = try await placeOrder(input)
                traceID = id
                spans = try await loadTrace(id, local: store)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
