import AVFoundation
import Foundation
import Speech

/// Turns a short question into text with Apple's speech recognition. It stays on
/// the phone whenever iOS supports that for the language.
///
/// Nothing here belongs to the main actor: iOS answers these callbacks on its own queues.
enum ATHLTHVoiceTranscriber {
    enum Failure: Error { case unavailable, noSpeech }

    static func locale(norwegian: Bool) -> Locale {
        Locale(identifier: norwegian ? "nb-NO" : "en-US")
    }

    static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    static func requestRecognition() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func staysOnPhone(norwegian: Bool) -> Bool {
        SFSpeechRecognizer(locale: locale(norwegian: norwegian))?.supportsOnDeviceRecognition == true
    }

    static func transcript(of file: URL, norwegian: Bool) async throws -> String {
        guard let recognizer = SFSpeechRecognizer(locale: locale(norwegian: norwegian)),
              recognizer.isAvailable else { throw Failure.unavailable }
        let request = SFSpeechURLRecognitionRequest(url: file)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.taskHint = .dictation

        let answer = ATHLTHTranscriptAnswer()
        let text = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                answer.wait(with: continuation)
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.isFinal {
                        answer.finish(.success(result.bestTranscription.formattedString))
                    } else if error != nil {
                        answer.finish(.failure(Failure.noSpeech))
                    }
                }
                answer.keep(recognizer, task)
            }
        } onCancel: {
            answer.cancel()
        }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { throw Failure.noSpeech }
        return String(clean.prefix(450))
    }
}

/// iOS may call back more than once, and a cancelled question must still finish
/// exactly once. The recogniser has to live until then.
private final class ATHLTHTranscriptAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String, Error>?
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var isDone = false

    func wait(with continuation: CheckedContinuation<String, Error>) {
        lock.lock()
        let alreadyDone = isDone
        if !alreadyDone { self.continuation = continuation }
        lock.unlock()
        if alreadyDone { continuation.resume(throwing: CancellationError()) }
    }

    func keep(_ recognizer: SFSpeechRecognizer, _ task: SFSpeechRecognitionTask) {
        lock.lock()
        let alreadyDone = isDone
        if !alreadyDone {
            self.recognizer = recognizer
            self.task = task
        }
        lock.unlock()
        if alreadyDone { task.cancel() }
    }

    func finish(_ result: Result<String, Error>) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        recognizer = nil
        task = nil
        isDone = true
        lock.unlock()
        waiting?.resume(with: result)
    }

    func cancel() {
        lock.lock()
        let running = task
        lock.unlock()
        running?.cancel()
        finish(.failure(CancellationError()))
    }
}

/// Said during a workout, these must never wait for a language model.
enum ATHLTHVoiceCoachSafety {
    private static let norwegianWarnings = [
        "brystsmert", "vondt i brystet", "smerter i brystet", "smerte i brystet", "trykk i brystet",
        "får ikke puste", "får ikke pusten", "klarer ikke å puste", "besvim", "svimer av"
    ]
    private static let englishWarnings = [
        "chest pain", "pain in my chest", "chest hurts", "can't breathe", "cannot breathe",
        "can t breathe", "pass out", "passing out", "faint"
    ]

    static func warning(for question: String, norwegian: Bool) -> String? {
        let words = question.lowercased().replacingOccurrences(of: "’", with: "'")
        guard (norwegianWarnings + englishWarnings).contains(where: { words.contains($0) }) else { return nil }
        return norwegian
            ? "Stopp økten nå og sett deg ned. Ring 113 med en gang ved brystsmerter, hvis du har problemer med å puste eller holder på å besvime. Si fra til noen i nærheten."
            : "Stop the workout now and sit down. Call your local emergency number right away if you have chest pain, trouble breathing or feel you may pass out. Tell someone nearby."
    }
}
