// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// What can be heard when it is done.
enum SoundEvent: String, CaseIterable {
    case tidied, removed, arranged, rule

    /// Nil: silence.
    var standard: Sounds.Sound? {
        switch self {
        case .tidied: return .blocks
        case .removed: return .broom
        case .arranged, .rule: return nil
        }
    }
}

/// Three short sounds. They are made of tones on the spot, so the app carries no recordings.
@MainActor
enum Sounds {
    enum Sound: String, CaseIterable {
        case blocks, broom, bell

        /// In seconds.
        fileprivate var length: Double {
            switch self {
            case .blocks: return 1.15
            case .broom: return 0.62
            case .bell: return 1.25
            }
        }
    }

    private static var ready: [Sound: NSSound] = [:]
    private nonisolated static let rate = 44_100.0

    static func play(_ sound: Sound) {
        let player = ready[sound] ?? NSSound(data: file(samples(sound)))
        ready[sound] = player
        player?.stop()
        player?.volume = 0.55
        player?.play()
    }

    nonisolated static func samples(_ sound: Sound) -> [Double] {
        var sum = [Double](repeating: 0, count: Int(rate * sound.length))
        func add(at start: Double, _ length: Double, _ value: (Double) -> Double) {
            let first = Int(start * rate)
            for index in first..<min(sum.count, first + Int(length * rate)) { sum[index] += value(Double(index - first) / rate) }
        }
        switch sound {
        case .blocks:
            // Three little blocks are put down side by side, each a bit higher, and the row rings.
            for (number, tone) in [784.0, 987.8, 1174.7, 1568].enumerated() {
                let isLast = number == 3, fade = isLast ? 0.26 : 0.075
                add(at: 0.095 * Double(number), isLast ? 0.86 : 0.4) { time in
                    let attack = min(1, time / 0.003)
                    let body = sin(2 * .pi * tone * time) * exp(-time / fade), ring = sin(2 * .pi * tone * 2.76 * time) * exp(-time / (fade * 0.28)) * 0.22
                    return attack * (body + ring) * (isLast ? 0.42 : 0.36)
                }
            }
        case .broom:
            // A sweep of the broom from high to low, and something soft lands.
            var seed: UInt32 = 20_261_223, low = 0.0, band = 0.0
            add(at: 0, 0.42) { time in
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Double(seed) / Double(UInt32.max) * 2 - 1, share = time / 0.42
                let tone = 2600 * pow(0.16, share), pull = 2 * sin(.pi * tone / rate)
                low += pull * band
                band += pull * (noise - low - 0.55 * band)
                return band * pow(sin(.pi * share), 1.6) * 0.34
            }
            add(at: 0.34, 0.26) { time in
                // The tone falls, so its waves are added up.
                let turns = 78 * time + 95 * 0.045 * (1 - exp(-time / 0.045))
                return min(1, time / 0.004) * sin(2 * .pi * turns) * exp(-time / 0.062) * 0.62
            }
        case .bell:
            // The overtones of a small bell fade the sooner the higher they are; a second tone close to the first makes it tremble.
            let tones = [(1.0, 1.0, 0.42), (2, 0.42, 0.30), (2.76, 0.30, 0.17), (4.07, 0.16, 0.10), (5.43, 0.09, 0.06)]
            add(at: 0, sound.length) { time in
                let ring = tones.reduce(0) { $0 + $1.1 * sin(2 * .pi * 1318.5 * $1.0 * time) * exp(-time / $1.2) } + 0.35 * sin(2 * .pi * 1322.6 * time) * exp(-time / 0.40)
                return ring * min(1, time / 0.0015) * 0.27
            }
        }
        // Both ends are silent, so that nothing clicks.
        let edge = Int(rate * 0.012)
        for index in 0..<edge { sum[sum.count - 1 - index] *= Double(index) / Double(edge) }
        return sum
    }

    /// A WAV file in memory: one channel, 16 bits.
    private static func file(_ samples: [Double]) -> Data {
        var data = Data()
        func text(_ text: String) { data.append(contentsOf: text.utf8) }
        func number<Number: FixedWidthInteger>(_ value: Number) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); number(UInt32(36 + samples.count * 2)); text("WAVEfmt ")
        number(UInt32(16)); number(UInt16(1)); number(UInt16(1)); number(UInt32(rate)); number(UInt32(rate) * 2); number(UInt16(2)); number(UInt16(16))
        text("data"); number(UInt32(samples.count * 2))
        for sample in samples { number(Int16(max(-1, min(1, sample)) * 32_000)) }
        return data
    }
}
