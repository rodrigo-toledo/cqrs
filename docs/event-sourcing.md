# Event Sourcing

State is derived from a sequence of events. The source of truth is the event log.

- Append-only, immutable events.
- Read models are projections of the event stream.