# TODO

## Live dictation mode follow-ups

- [ ] **Review: tentatively paste `unconfirmedSegments` and rewrite.**
  Live mode v1 only pastes `confirmedSegments` from WhisperKit's `AudioStreamTranscriber`, which adds latency equal to the confirmation threshold. A lower-latency alternative is to also paste `unconfirmedSegments` as they arrive and rewrite them (via backspace + re-paste) when they get revised.
