import Foundation

enum DictationEvent {
    case startRecording
    case stopRecording
    case beginInsertion
    case succeed
    case finishLiveSession
    case fail(AppFailure)
    case cancel
    case reset
}

struct DictationStateMachine {
    private(set) var phase: DictationPhase = .idle

    mutating func transition(_ event: DictationEvent) throws {
        switch event {
        case .reset:
            phase = .idle
        case .fail(let failure):
            phase = .error(AppErrorMapper.map(failure))
        case .startRecording:
            switch phase {
            case .idle, .success, .error:
                phase = .recording
            case .recording, .processing, .inserting:
                throw AppFailure.stateViolation(
                    .invalidDictationTransition(phase: "\(phase)", event: "\(event)")
                )
            }
        case .stopRecording:
            switch phase {
            case .recording:
                phase = .processing
            case .idle, .processing, .inserting, .success, .error:
                throw AppFailure.stateViolation(
                    .invalidDictationTransition(phase: "\(phase)", event: "\(event)")
                )
            }
        case .beginInsertion:
            switch phase {
            case .processing:
                phase = .inserting
            case .idle, .recording, .inserting, .success, .error:
                throw AppFailure.stateViolation(
                    .invalidDictationTransition(phase: "\(phase)", event: "\(event)")
                )
            }
        case .succeed:
            switch phase {
            case .processing, .inserting:
                phase = .success
            case .idle, .recording, .success, .error:
                throw AppFailure.stateViolation(
                    .invalidDictationTransition(phase: "\(phase)", event: "\(event)")
                )
            }
        case .finishLiveSession:
            switch phase {
            case .recording:
                phase = .success
            case .idle, .processing, .inserting, .success, .error:
                throw AppFailure.stateViolation(
                    .invalidDictationTransition(phase: "\(phase)", event: "\(event)")
                )
            }
        case .cancel:
            switch phase {
            case .recording, .processing, .inserting:
                phase = .idle
            case .idle, .success, .error:
                throw AppFailure.stateViolation(
                    .invalidDictationTransition(phase: "\(phase)", event: "\(event)")
                )
            }
        }
    }
}
