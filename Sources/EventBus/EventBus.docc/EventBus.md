# ``EventBus``

Publish typed events and deliver them to independent asynchronous subscribers in the same process.

## Overview

Define an ``Event`` type for each message your application sends. A bus routes each publication by its concrete Swift type and delivers an ``EventEnvelope`` to each active subscription for that type. The envelope carries the payload, timestamp, metadata, and context for related events.

Use the library with Swift 6.4 or later on Linux and supported Apple platforms. Optional SwiftPM traits add integrations for dependency injection, logging, metrics, tracing, and Instruments.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:DeliveryAndContext>
- <doc:Observability>
- ``EventBus/EventBus``
- ``Event``
- ``EventEnvelope``
- ``EventBusProtocol``
- ``EventPublisher``
- ``EventSubscriber``
- ``EventSubscription``

### Examples

- <doc:BookEvents>
- <doc:ServiceTracing>

### Configure delivery

- ``EventBusConfiguration``
- ``BufferingPolicy``
- ``DeduplicationPolicy``
- ``PublishResult``
- ``DeliveryReport``

### Propagate context

- ``EventContext``
- ``EventContextKey``
- ``EventContextValues``

### Observe the bus

- ``EventBusInstrumentation``
- ``EventBusObserver``
- ``EventBusObservation``
