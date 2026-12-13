import PhotosUI
import Supabase
import SwiftUI
import UIKit
import Vision

/// Balanced, deterministic shortlist for the vision API's bounded context.
/// Without this, the first 100 alphabetically sorted exercises can all be
/// from a small set of movement names and miss the scanned equipment.
enum ATHLTHEquipmentScanCandidateSelector {
    static func select(
        from exercises: [ExerciseLibraryEntry],
        limit: Int = 100
    ) -> [ExerciseLibraryEntry] {
        guard limit > 0 else { return [] }
        let ordered = exercises
            .filter { $0.source != .custom }
            .sorted {
                $0.name.localizedStandardCompare($1.name)
                    == .orderedAscending
            }

        var groups: [String: [ExerciseLibraryEntry]] = [:]
        for exercise in ordered {
            let equipment = exercise.exercise.equipment.first?
                .lowercased() ?? "other"
            let muscle = exercise.bodyPart?.lowercased()
                ?? exercise.exercise.primaryMuscles.first?.lowercased()
                ?? "other"
            groups[equipment + ":" + muscle, default: []].append(exercise)
        }

        let keys = groups.keys.sorted()
        var indices = Dictionary(uniqueKeysWithValues:
            keys.map { ($0, 0) })
        var result: [ExerciseLibraryEntry] = []
        result.reserveCapacity(min(ordered.count, limit))
        while result.count < limit {
            var advanced = false
            for key in keys {
                let index = indices[key, default: 0]
                guard let group = groups[key],
                      group.indices.contains(index) else { continue }
                result.append(group[index])
                indices[key] = index + 1
                advanced = true
                if result.count == limit { break }
            }
            if !advanced { break }
        }
        return result
    }
}

struct ATHLTHEquipmentScanResponse: Decodable {
    let equipmentName: String
    let confidence: String
    let explanation: String
    let exerciseIDs: [String]

    /// Reject uncertain, unknown and duplicate IDs even if an AI response is malformed.
    func matchedExercises(in candidates: [ExerciseLibraryEntry]) -> [ExerciseLibraryEntry] {
        guard confidence == "high" || confidence == "medium" else { return [] }
        let byID = Dictionary(candidates.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return exerciseIDs.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return byID[id]
        }
    }
}

enum ATHLTHEquipmentScannerError: LocalizedError, Equatable {
    case invalidPhoto
    case imageTooLarge
    case providerPayloadTooLarge
    case signInRequired
    case premiumRequired
    case rateLimited
    case temporarilyUnavailable
    case timedOut
    case connectionFailed
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidPhoto:
            return ATHLTHLocalization.choose(
                english: "Could not read the image. Take another photo.",
                norwegian: "Kunne ikke lese bildet. Ta et nytt bilde."
            )
        case .imageTooLarge:
            return ATHLTHLocalization.choose(
                english: "The image could not be reduced enough. Try a simpler photo.",
                norwegian: "Bildet kunne ikke gjøres lite nok. Prøv et enklere bilde."
            )
        case .providerPayloadTooLarge:
            return ATHLTHLocalization.choose(
                english: "The image service rejected the photo size. Try another photo.",
                norwegian: "Bildet ble avvist fordi filen er for stor. Prøv et nytt bilde."
            )
        case .signInRequired:
            return ATHLTHLocalization.choose(
                english: "Your session has expired. Sign in again to scan equipment.",
                norwegian: "Innloggingen har utløpt. Logg inn på nytt for å skanne."
            )
        case .premiumRequired:
            return ATHLTHLocalization.choose(
                english: "The scanner requires an active ATHLTH+ subscription.",
                norwegian: "Skanneren krever et aktivt ATHLTH+-abonnement."
            )
        case .rateLimited:
            return ATHLTHLocalization.choose(
                english: "The AI service is busy or you reached the scan limit. Try later.",
                norwegian: "AI-tjenesten er opptatt eller skannegrensen er nådd. Prøv senere."
            )
        case .temporarilyUnavailable:
            return ATHLTHLocalization.choose(
                english: "Image analysis is temporarily unavailable. Try again later.",
                norwegian: "Bildeanalysen er midlertidig utilgjengelig. Prøv igjen senere."
            )
        case .timedOut:
            return ATHLTHLocalization.choose(
                english: "The analysis took too long. Try again.",
                norwegian: "Analysen tok for lang tid. Prøv igjen."
            )
        case .connectionFailed:
            return ATHLTHLocalization.choose(
                english: "Could not connect to the image service. Check your internet connection.",
                norwegian: "Kunne ikke koble til bildetjenesten. Sjekk internettforbindelsen."
            )
        case .invalidResponse:
            return ATHLTHLocalization.choose(
                english: "The image service sent an unreadable answer. Try again.",
                norwegian: "Bildetjenesten ga et ugyldig svar. Prøv igjen."
            )
        }
    }

    private struct ServiceFailure: Decodable {
        let code: String?
    }

    static func from(_ error: Error) -> ATHLTHEquipmentScannerError {
        if let known = error as? ATHLTHEquipmentScannerError { return known }
        if let service = error as? FunctionsError {
            switch service {
            case .relayError:
                return .connectionFailed
            case let .httpError(status, data):
                let code = (try? JSONDecoder().decode(ServiceFailure.self, from: data))?.code
                switch code {
                case "VISION_PAYLOAD_TOO_LARGE": return .providerPayloadTooLarge
                case "VISION_TIMEOUT": return .timedOut
                case "VISION_NETWORK_ERROR": return .connectionFailed
                case "VISION_RATE_LIMIT", "AI_RATE_LIMIT": return .rateLimited
                case "PREMIUM_REQUIRED": return .premiumRequired
                case "VISION_INVALID_RESPONSE": return .invalidResponse
                default: break
                }
                switch status {
                case 401: return .signInRequired
                case 403: return .premiumRequired
                case 413: return .providerPayloadTooLarge
                case 429: return .rateLimited
                case 504: return .timedOut
                default: return .temporarilyUnavailable
                }
            }
        }
        if let urlError = error as? URLError {
            return urlError.code == .timedOut ? .timedOut : .connectionFailed
        }
        if error is DecodingError { return .invalidResponse }
        return .temporarilyUnavailable
    }
}

/// Generate a bounded JPEG with exactly 1 pixel per renderer point.
/// The old default UIGraphicsImageRenderer used the iPhone's 3x display
/// scale, silently increasing a nominally 1000px photo to 3000px and
/// generating requests that Groq rejects with HTTP 413.
@MainActor
enum ATHLTHEquipmentPhotoEncoder {
    static let maximumJPEGBytes = 240_000

    static func jpegData(for image: UIImage) throws -> Data {
        let original = image.size
        guard original.width.isFinite, original.height.isFinite,
              original.width > 0, original.height > 0 else {
            throw ATHLTHEquipmentScannerError.invalidPhoto
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let options: [(side: CGFloat, quality: CGFloat)] = [
            (800, 0.60), (680, 0.48), (540, 0.40)
        ]
        for option in options {
            let factor = min(1, option.side / max(original.width, original.height))
            let dimensions = CGSize(
                width: max(1, (original.width * factor).rounded()),
                height: max(1, (original.height * factor).rounded())
            )
            let renderer = UIGraphicsImageRenderer(size: dimensions, format: format)
            let rendered = renderer.image { _ in
                UIColor.white.setFill()
                UIRectFill(CGRect(origin: .zero, size: dimensions))
                image.draw(in: CGRect(origin: .zero, size: dimensions))
            }
            if let data = rendered.jpegData(compressionQuality: option.quality),
               !data.isEmpty, data.count <= maximumJPEGBytes {
                return data
            }
        }
        throw ATHLTHEquipmentScannerError.imageTooLarge
    }
}

/// Specific equipment labels only. A generic gym or weights label is
/// not sufficient to identify an apparatus.
enum ATHLTHLocalEquipmentRecognition {
    static func key(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func family(_ text: String) -> String? {
        let aliases: [String: [String]] = [
            "dumbbell": ["dumbbell", "dumbbells", "hantel", "manualer"],
            "barbell": ["barbell", "barbells", "vektstang"],
            "kettlebell": ["kettlebell", "kettle bell"],
            "treadmill": ["treadmill", "tredemølle"],
            "stationary bike": ["stationary bike", "exercise bike", "stationary bicycle", "spinning bike"],
            "rowing machine": ["rowing machine", "romaskin"],
            "elliptical": ["elliptical", "elliptical trainer"],
            "pull up bar": ["pull up bar", "chin up bar"],
            "resistance band": ["resistance band", "exercise band", "treningsstrikk"],
            "cable machine": ["cable machine", "cable station", "kabelapparat", "cable"]
        ]
        return aliases.first { $0.value.contains(key(text)) }?.key
    }

    static func suggestion(observations: [(String, Float)], options: [String]) -> String? {
        let families = Set(observations.filter { $0.1.isFinite && (0.65...1).contains($0.1) }
            .compactMap { family($0.0) })
        guard families.count == 1, let match = families.first else { return nil }
        return options.first { family($0) == match }
    }

    static func matching(equipment: String, entries: [ExerciseLibraryEntry]) -> [ExerciseLibraryEntry] {
        guard !key(equipment).isEmpty else { return [] }
        let category = family(equipment)
        var seen = Set<UUID>()
        return entries.filter { entry in
            entry.exercise.equipment.contains {
                key($0) == key(equipment) || (category != nil && family($0) == category)
            } && seen.insert(entry.id).inserted
        }.sorted {
            if ($0.source == .custom) != ($1.source == .custom) { return $0.source == .custom }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }
}

@MainActor
final class ATHLTHEquipmentVisionService {
    func analyze(image: UIImage, options: [String]) async throws -> String? {
        let data = try ATHLTHEquipmentPhotoEncoder.jpegData(for: image)
        let work = Task.detached(priority: .userInitiated) { () throws -> String? in
            try Task.checkCancellation()
            let request = VNClassifyImageRequest()
            try VNImageRequestHandler(data: data, options: [:]).perform([request])
            try Task.checkCancellation()
            let labels = (request.results ?? []).prefix(12).map { ($0.identifier, $0.confidence) }
            return ATHLTHLocalEquipmentRecognition.suggestion(observations: labels, options: options)
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: { work.cancel() }
    }
}

/// Camera stills only; no photo is sent to an AI provider.
struct ATHLTHEquipmentCameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.cameraCaptureMode = .photo
        controller.allowsEditing = false
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, onCancel: onCancel)
    }

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (UIImage) -> Void
        let onCancel: () -> Void

        init(onCapture: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onCapture = onCapture
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onCapture(image)
            } else {
                onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}

enum ATHLTHEquipmentVisionOutcome: Equatable {
    case match(String)
    case noMatch
    case unavailable

    var reportValue: String {
        switch self {
        case .match(let name): return name
        case .noMatch: return "No reliable match"
        case .unavailable: return "Recognition unavailable"
        }
    }
}

/// Text-only, user-reviewable support draft. No photo, location, health data
/// or private exercise names are included automatically.
struct ATHLTHEquipmentFeedbackDraft: Identifiable {
    let id = UUID()
    let subject = "ATHLTH Vision – equipment feedback"
    let message: String

    init(outcome: ATHLTHEquipmentVisionOutcome?, selectedEquipment: String,
         publicExerciseNames: [String], privateExerciseCount: Int,
         hasExerciseResults: Bool, appVersion: String, osVersion: String) {
        let names = publicExerciseNames.prefix(40).map { String($0.prefix(60)) }
        let selected = selectedEquipment.isEmpty ? "Not selected" : String(selectedEquipment.prefix(120))
        let recognized = String((outcome?.reportValue ?? "Not scanned (manual selection)").prefix(120))
        let exercises = !hasExerciseResults ? "Not requested" : (names.isEmpty ? "None" : names.joined(separator: ", "))
        message = [
            "Apple Vision / ATHLTH equipment scanner",
            "App: " + String(appVersion.prefix(60)),
            "OS: " + String(osVersion.prefix(60)),
            "Vision suggestion: " + recognized,
            "Selected equipment: " + selected,
            "Library suggestions (public): " + exercises,
            "Private exercise suggestions omitted: " + String(privateExerciseCount),
            "",
            ATHLTHLocalization.choose(
                english: "What was wrong? (wrong equipment, wrong exercise, missing exercise or other):",
                norwegian: "Hva var feil? (feil apparat, feil øvelse, manglende øvelse eller annet):"
            ),
            "",
            ATHLTHLocalization.choose(
                english: "Correct equipment / exercise (if known):",
                norwegian: "Riktig apparat / øvelse (hvis kjent):"
            ),
            ""
        ].joined(separator: "\n")
    }
}
