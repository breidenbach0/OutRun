//
// OutRun
// Copyright (C) 2026 agnoss
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see https://www.gnu.org/licenses/.
//

import Foundation

/// Builds a lightweight in-memory WAV two-note chime (880 Hz → 1318.5 Hz) with smooth fade envelopes.
enum SignalTone {

    static let chimeWAVData: Data = makeTwoNoteChimeWAV()

    private static func makeTwoNoteChimeWAV() -> Data {
        let sampleRate = 44_100
        let amplitude: Double = 0.35
        let note1Samples = buildSineNote(frequency: 880.0, duration: 0.13, sampleRate: sampleRate, amplitude: amplitude)
        let gapSamples = [Int16](repeating: 0, count: Int(Double(sampleRate) * 0.03))
        let note2Samples = buildSineNote(frequency: 1318.51, duration: 0.16, sampleRate: sampleRate, amplitude: amplitude)
        let allSamples = note1Samples + gapSamples + note2Samples

        let byteRate = sampleRate * 2
        let dataByteCount = allSamples.count * 2
        let chunkSize = 36 + dataByteCount

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.appendLittleEndian(UInt32(chunkSize))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(UInt32(sampleRate))
        data.appendLittleEndian(UInt32(byteRate))
        data.appendLittleEndian(UInt16(2))
        data.appendLittleEndian(UInt16(16))
        data.append(contentsOf: "data".utf8)
        data.appendLittleEndian(UInt32(dataByteCount))
        for sample in allSamples {
            data.appendLittleEndian(sample)
        }
        return data
    }

    private static func buildSineNote(frequency: Double, duration: Double, sampleRate: Int, amplitude: Double) -> [Int16] {
        let count = Int(Double(sampleRate) * duration)
        let fadeSamples = max(1, min(count / 4, Int(Double(sampleRate) * 0.018)))
        var samples = [Int16]()
        samples.reserveCapacity(count)
        for index in 0..<count {
            let phase = 2.0 * .pi * frequency * Double(index) / Double(sampleRate)
            var envelope = 1.0
            if index < fadeSamples {
                envelope = Double(index) / Double(fadeSamples)
            } else if index > count - fadeSamples {
                envelope = Double(count - index) / Double(fadeSamples)
            }
            let value = sin(phase) * amplitude * envelope
            let clamped = max(-1.0, min(1.0, value))
            samples.append(Int16(clamped * Double(Int16.max)))
        }
        return samples
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { buffer in
            append(contentsOf: buffer)
        }
    }
}
