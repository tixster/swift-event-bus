import ServiceTracingSupport
import SwiftUI

struct TraceFlowView: View {
    let spans: [TraceSpan]

    var body: some View {
        if let start = spans.first?.startedAt {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(ServiceStage.group(spans)) { stage in
                    stageView(stage, start: start)
                    if let handoff = stage.handoff {
                        handoffView(handoff)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func stageView(_ stage: ServiceStage, start: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(serviceTitle(stage.entry.service), systemImage: serviceIcon(stage.entry.service))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("+\(traceMilliseconds((stage.entry.startedAt - start) * 1_000))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        "Started at \(traceMilliseconds((stage.entry.startedAt - start) * 1_000))"
                    )
            }

            ForEach(stage.operations) { operation in
                VStack(alignment: .leading, spacing: 4) {
                    Text(operation.span.eventName ?? operation.span.operation)
                        .font(.subheadline.monospaced())
                    if let handler = operation.handler {
                        timings(
                            "Publish",
                            operation.span.durationMilliseconds,
                            "Handler",
                            handler.durationMilliseconds
                        )
                    } else {
                        LabeledContent(operation.span.eventName == nil ? "Duration" : operation.span.operation) {
                            Text(traceMilliseconds(operation.span.durationMilliseconds))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func handoffView(_ handoff: HTTPHandoff) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(
                "\(serviceTitle(handoff.client.service)) → \(serviceTitle(handoff.server.service))",
                systemImage: "arrow.down"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            Text(handoff.client.operation)
                .font(.caption.monospaced())
            timings("Round trip", handoff.client.durationMilliseconds, "Server", handoff.server.durationMilliseconds)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func timings(_ leftLabel: String, _ left: Double, _ rightLabel: String, _ right: Double) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                timing(leftLabel, left)
                timing(rightLabel, right)
            }
            VStack(alignment: .leading, spacing: 4) {
                timing(leftLabel, left)
                timing(rightLabel, right)
            }
        }
        .font(.caption)
        .monospacedDigit()
    }

    private func timing(_ label: String, _ duration: Double) -> some View {
        Text("\(Text(label).foregroundStyle(.secondary)) \(traceMilliseconds(duration))")
    }
}

struct TraceDetailsView: View {
    let traceID: String
    let spans: [TraceSpan]

    var body: some View {
        DisclosureGroup("Trace details (\(spans.count) spans)") {
            VStack(alignment: .leading, spacing: 4) {
                Text("Trace ID")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(traceID)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
            if let start = spans.first?.startedAt {
                ForEach(spans) { span in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(serviceTitle(span.service)) · \(span.operation)")
                            .font(.subheadline.weight(.medium))
                        if let eventName = span.eventName {
                            Text(eventName)
                                .font(.caption.monospaced())
                        }
                        Text(
                            "Start +\(traceMilliseconds((span.startedAt - start) * 1_000)) · Duration \(traceMilliseconds(span.durationMilliseconds))"
                        )
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

func traceMilliseconds(_ value: Double) -> String {
    "\(value.formatted(.number.precision(.fractionLength(2)))) ms"
}

private func serviceTitle(_ service: String) -> String {
    switch service {
    case "macOS", "iOS": "\(service) app"
    case "orders": "Orders"
    case "billing": "Billing"
    default: service
    }
}

private func serviceIcon(_ service: String) -> String {
    switch service {
    case "macOS": "desktopcomputer"
    case "iOS": "iphone"
    default: "server.rack"
    }
}

private struct ServiceStage: Identifiable {
    let entry: TraceSpan
    let operations: [StageOperation]
    let handoff: HTTPHandoff?

    var id: String { entry.id }

    static func group(_ spans: [TraceSpan]) -> [ServiceStage] {
        var groups: [[TraceSpan]] = []
        for span in spans {
            if groups.last?.last?.service == span.service {
                groups[groups.count - 1].append(span)
            } else {
                groups.append([span])
            }
        }
        let handoffs = zip(groups, groups.dropFirst()).map { source, destination in
            HTTPHandoff(client: source.last, server: destination.first)
        }
        return groups.indices.compactMap { index in
            let group = groups[index]
            guard let entry = group.first else { return nil }
            let incoming = index > 0 ? handoffs[index - 1] : nil
            let outgoing = index < handoffs.count ? handoffs[index] : nil
            let local = group.dropFirst(incoming == nil ? 0 : 1).dropLast(outgoing == nil ? 0 : 1)
            return ServiceStage(entry: entry, operations: StageOperation.group(local), handoff: outgoing)
        }
    }
}

private struct HTTPHandoff {
    let client: TraceSpan
    let server: TraceSpan

    init?(client: TraceSpan?, server: TraceSpan?) {
        guard let client, let server, server.parentID == client.id,
            client.eventName == nil, server.eventName == nil, client.operation == server.operation,
            client.operation.hasPrefix("POST ")
        else {
            return nil
        }
        self.client = client
        self.server = server
    }
}

private struct StageOperation: Identifiable {
    let span: TraceSpan
    let handler: TraceSpan?

    var id: String { span.id }

    static func group(_ spans: ArraySlice<TraceSpan>) -> [StageOperation] {
        var remaining = spans
        var operations: [StageOperation] = []
        while let span = remaining.popFirst() {
            if span.operation == "event.publish", let next = remaining.first, next.operation == "event.consume",
                next.parentID == span.id, next.eventName == span.eventName
            {
                operations.append(StageOperation(span: span, handler: remaining.popFirst()))
            } else {
                operations.append(StageOperation(span: span, handler: nil))
            }
        }
        return operations
    }
}
