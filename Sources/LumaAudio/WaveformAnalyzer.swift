@preconcurrency import Accelerate
@preconcurrency import AVFoundation
import Foundation

public struct WaveformAnalysis: Sendable {
    public let peaks: [Float]
    public let spectrogramColumns: [[Float]]
    public let rmsDB: Float
    public let peakDB: Float
    public let estimatedLUFS: Float

    public init(
        peaks: [Float],
        spectrogramColumns: [[Float]],
        rmsDB: Float,
        peakDB: Float,
        estimatedLUFS: Float
    ) {
        self.peaks = peaks
        self.spectrogramColumns = spectrogramColumns
        self.rmsDB = rmsDB
        self.peakDB = peakDB
        self.estimatedLUFS = estimatedLUFS
    }
}

public enum WaveformAnalyzer {
    public static func analyze(samples: [Float], binCount: Int = 240, fftSize: Int = 512) -> WaveformAnalysis {
        guard !samples.isEmpty else {
            return WaveformAnalysis(peaks: [], spectrogramColumns: [], rmsDB: -90, peakDB: -90, estimatedLUFS: -70)
        }

        // 1. Multi-resolution peak envelope
        let actualBins = max(1, min(binCount, samples.count))
        let strideLen = max(1, samples.count / actualBins)
        var peaks: [Float] = []
        peaks.reserveCapacity(actualBins)

        for i in 0..<actualBins {
            let start = i * strideLen
            let end = min(samples.count, start + strideLen)
            var maxVal: Float = 0
            if end > start {
                samples[start..<end].withUnsafeBufferPointer { buf in
                    vDSP_maxmgv(buf.baseAddress!, 1, &maxVal, vDSP_Length(end - start))
                }
            }
            peaks.append(min(1.0, maxVal))
        }

        // 2. RMS & Peak dB
        var rms: Float = 0
        var peak: Float = 0
        samples.withUnsafeBufferPointer { buf in
            vDSP_rmsqv(buf.baseAddress!, 1, &rms, vDSP_Length(samples.count))
            vDSP_maxmgv(buf.baseAddress!, 1, &peak, vDSP_Length(samples.count))
        }
        let rmsDB = 20.0 * log10(max(1e-6, rms))
        let peakDB = 20.0 * log10(max(1e-6, peak))
        let estimatedLUFS = rmsDB - 0.691

        // 3. Spectrogram via vDSP DFT / FFT
        let columns = computeSpectrogram(samples: samples, fftSize: fftSize, maxColumns: 96)

        return WaveformAnalysis(
            peaks: peaks,
            spectrogramColumns: columns,
            rmsDB: rmsDB,
            peakDB: peakDB,
            estimatedLUFS: estimatedLUFS
        )
    }

    public static func computeSpectrogram(samples: [Float], fftSize: Int = 512, maxColumns: Int = 96) -> [[Float]] {
        let n = fftSize
        let log2n = vDSP_Length(log2(Float(n)))
        guard (1 << Int(log2n)) == n, samples.count >= n,
              let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            return []
        }
        defer { vDSP_destroy_fftsetup(fftSetup) }

        var window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))

        let columnCount = max(1, min(maxColumns, samples.count / n))
        let step = max(1, (samples.count - n) / max(1, columnCount))
        let halfN = n / 2
        let displayBins = 32
        var result: [[Float]] = []
        result.reserveCapacity(columnCount)

        var real = [Float](repeating: 0, count: halfN)
        var imag = [Float](repeating: 0, count: halfN)
        var windowed = [Float](repeating: 0, count: n)

        for col in 0..<columnCount {
            let offset = min(samples.count - n, col * step)
            for i in 0..<n {
                windowed[i] = samples[offset + i] * window[i]
            }

            real.withUnsafeMutableBufferPointer { realPtr in
                imag.withUnsafeMutableBufferPointer { imagPtr in
                    var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                    windowed.withUnsafeBufferPointer { winPtr in
                        winPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { complexPtr in
                            vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfN))
                        }
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    var mags = [Float](repeating: 0, count: halfN)
                    vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(halfN))

                    var downsampled = [Float](repeating: 0, count: displayBins)
                    let group = max(1, halfN / displayBins)
                    for b in 0..<displayBins {
                        let lo = b * group
                        let hi = min(halfN, lo + group)
                        var avg: Float = 0
                        for k in lo..<hi {
                            avg += sqrt(max(0, mags[k]))
                        }
                        avg /= Float(max(1, hi - lo))
                        let normalized = min(1.0, max(0.0, log10(1.0 + avg * 0.25) / 2.2))
                        downsampled[b] = normalized
                    }
                    result.append(downsampled)
                }
            }
        }
        return result
    }
}
