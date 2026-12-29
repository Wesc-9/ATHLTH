import Foundation

/// Short, soft sounds made in memory: one says «now», one says «got it».
enum ATHLTHMotionTone: CaseIterable {
    case now, counted

    private var notes: [Double] {
        switch self {
        case .now: return [659.25]
        case .counted: return [783.99, 1_046.5]
        }
    }

    /// A mono 16-bit WAV file.
    func wave(sampleRate: Int = 44_100) -> Data {
        let framesPerNote = sampleRate * 12 / 100
        var sound = Data(capacity: notes.count * framesPerNote * 2)
        for note in notes {
            for frame in 0..<framesPerNote {
                let time = Double(frame) / Double(sampleRate)
                let progress = Double(frame) / Double(framesPerNote)
                // Rises and falls gently, so there is no click at either end.
                let loudness = sin(Double.pi * progress) * 0.35
                let value = Int16(sin(2 * Double.pi * note * time) * loudness * 32_767)
                Self.append(value, to: &sound)
            }
        }
        var file = Data("RIFF".utf8)
        Self.append(UInt32(36 + sound.count), to: &file)
        file.append(Data("WAVEfmt ".utf8))
        Self.append(UInt32(16), to: &file)
        Self.append(UInt16(1), to: &file)
        Self.append(UInt16(1), to: &file)
        Self.append(UInt32(sampleRate), to: &file)
        Self.append(UInt32(sampleRate * 2), to: &file)
        Self.append(UInt16(2), to: &file)
        Self.append(UInt16(16), to: &file)
        file.append(Data("data".utf8))
        Self.append(UInt32(sound.count), to: &file)
        file.append(sound)
        return file
    }

    private static func append<Value: FixedWidthInteger>(_ value: Value, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
