//
//  Spectrum.swift
//  TunerKit
//
//  The one platform-specific step in pitch detection: turning a windowed
//  buffer into a power spectrum. Accelerate does it on Apple platforms; a
//  pure-Swift FFT does it everywhere else (Android), and in tests.
//

#if canImport(Accelerate)
import Accelerate
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#endif

/// Which FFT computes the spectrum.
nonisolated enum SpectrumBackendKind: Sendable, CaseIterable {
    /// Apple's vDSP. Only on Apple platforms.
    case accelerate
    /// Pure Swift. Everywhere.
    case portable

    /// Accelerate where it exists, unless the build defines
    /// `TUNERKIT_PORTABLE_FFT` (to test the portable path on a Mac).
    static var preferred: SpectrumBackendKind {
        #if canImport(Accelerate) && !TUNERKIT_PORTABLE_FFT
        .accelerate
        #else
        .portable
        #endif
    }

    /// The kinds this platform can run.
    static var available: [SpectrumBackendKind] {
        #if canImport(Accelerate)
        [.accelerate, .portable]
        #else
        [.portable]
        #endif
    }
}

/// Computes `|X[k]|²`, the squared magnitude of the DFT of a real buffer, for
/// bins `0 ..< count/2`. Bin 0 (the average, and where Accelerate packs the
/// Nyquist value) is set to 0: it's never a pitch.
///
/// Both backends return the same scale: the plain mathematical DFT,
/// `X[k] = Σ x[n]·e^(−2πikn/N)`.
nonisolated struct PowerSpectrum {

    let count: Int
    private let backend: Backend

    private enum Backend {
        #if canImport(Accelerate)
        case accelerate(vDSP.DiscreteFourierTransform<Float>)
        #endif
        case portable(PortableRealFFT)
    }

    /// - Precondition: `count` is a power of two, at least 4. `kind` is
    ///   available on this platform.
    init(count: Int, kind: SpectrumBackendKind = .preferred) {
        precondition(count >= 4 && count & (count - 1) == 0,
                     "FFT size must be a power of two, at least 4")
        self.count = count
        switch kind {
        case .accelerate:
            #if canImport(Accelerate)
            do {
                backend = .accelerate(try vDSP.DiscreteFourierTransform(
                    count: count,
                    direction: .forward,
                    transformType: .complexReal,
                    ofType: Float.self
                ))
            } catch {
                preconditionFailure("Couldn't create a \(count)-point FFT: \(error)")
            }
            #else
            preconditionFailure("Accelerate isn't available on this platform")
            #endif
        case .portable:
            backend = .portable(PortableRealFFT(count: count))
        }
    }

    /// The power spectrum of `samples`, which must be `count` long.
    func callAsFunction(_ samples: [Float]) -> [Float] {
        precondition(samples.count == count, "Expected \(count) samples, got \(samples.count)")
        var spectrum: [Float]
        switch backend {
        #if canImport(Accelerate)
        case .accelerate(let dft):
            // For real input, vDSP wants the even samples as the "real" half
            // and the odd ones as the "imaginary" half. Its output is twice
            // the mathematical DFT, so its squares are 4×: scale them back.
            let evens = stride(from: 0, to: count, by: 2).map { samples[$0] }
            let odds  = stride(from: 1, to: count, by: 2).map { samples[$0] }
            let (real, imaginary) = dft.transform(real: evens, imaginary: odds)
            spectrum = vDSP.multiply(0.25, vDSP.add(vDSP.square(real), vDSP.square(imaginary)))
        #endif
        case .portable(let fft):
            spectrum = fft.powerSpectrum(samples)
        }
        spectrum[0] = 0
        return spectrum
    }
}

/// A radix-2 FFT of a real buffer, in pure Swift.
///
/// The usual trick for real input: pack the `N` real samples into `N/2`
/// complex ones (evens as real parts, odds as imaginary), run a complex FFT
/// of half the size, then untangle the result into bins `0 ..< N/2` of the
/// real signal's DFT. Works in Double for accuracy; all tables are built
/// once, at init.
nonisolated struct PortableRealFFT: Sendable {

    /// The real buffer's length, N.
    let count: Int

    /// Half of N: the complex FFT's size.
    private let half: Int

    /// Bit-reversed position of each index in `0 ..< half`.
    private let bitReversed: [Int]

    /// cos and sin of `2πk/half` for `k` in `0 ..< half/2`: the complex
    /// FFT's twiddle factors.
    private let cosines: [Double]
    private let sines: [Double]

    /// cos and sin of `2πk/N` for `k` in `0 ..< half`: for untangling.
    private let splitCosines: [Double]
    private let splitSines: [Double]

    init(count: Int) {
        precondition(count >= 4 && count & (count - 1) == 0,
                     "FFT size must be a power of two, at least 4")
        self.count = count
        half = count / 2

        let bits = half.trailingZeroBitCount
        bitReversed = (0..<half).map { index in
            var reversed = 0
            var value = index
            for _ in 0..<bits {
                reversed = (reversed << 1) | (value & 1)
                value >>= 1
            }
            return reversed
        }

        let half = count / 2
        cosines = (0..<max(1, half / 2)).map { cos(2 * .pi * Double($0) / Double(half)) }
        sines   = (0..<max(1, half / 2)).map { sin(2 * .pi * Double($0) / Double(half)) }
        splitCosines = (0..<half).map { cos(2 * .pi * Double($0) / Double(count)) }
        splitSines   = (0..<half).map { sin(2 * .pi * Double($0) / Double(count)) }
    }

    /// `|X[k]|²` for `k` in `0 ..< N/2`.
    func powerSpectrum(_ samples: [Float]) -> [Float] {
        var real = [Double](repeating: 0, count: half)
        var imaginary = [Double](repeating: 0, count: half)
        for index in 0..<half {
            let target = bitReversed[index]
            real[target] = Double(samples[2 * index])
            imaginary[target] = Double(samples[2 * index + 1])
        }

        // Iterative Cooley–Tukey on the packed buffer.
        var size = 2
        while size <= half {
            let halfSize = size / 2
            let step = half / size
            var start = 0
            while start < half {
                for offset in 0..<halfSize {
                    let c = cosines[offset * step]
                    let s = sines[offset * step]
                    let a = start + offset
                    let b = a + halfSize
                    // (re, im) of e^(−iθ) × z[b]
                    let tr = c * real[b] + s * imaginary[b]
                    let ti = c * imaginary[b] - s * real[b]
                    real[b] = real[a] - tr
                    imaginary[b] = imaginary[a] - ti
                    real[a] += tr
                    imaginary[a] += ti
                }
                start += size
            }
            size *= 2
        }

        // Untangle: with Z the packed FFT, E (evens) and O (odds) are
        //   E[k] = (Z[k] + conj Z[−k]) / 2,   O[k] = (Z[k] − conj Z[−k]) / 2i,
        // and the real signal's X[k] = E[k] + e^(−2πik/N)·O[k].
        var spectrum = [Float](repeating: 0, count: half)
        for k in 0..<half {
            let mirror = (half - k) % half
            let zr = real[k], zi = imaginary[k]
            let mr = real[mirror], mi = -imaginary[mirror]     // conj Z[−k]

            let er = (zr + mr) / 2, ei = (zi + mi) / 2
            // (Z − conj Z[−k]) / 2i = (b + i·(−a)) / 2 for a + ib
            let dr = zr - mr, di = zi - mi
            let or = di / 2, oi = -dr / 2

            let c = splitCosines[k], s = splitSines[k]
            // e^(−iθ) × O
            let wr = c * or + s * oi
            let wi = c * oi - s * or

            let xr = er + wr, xi = ei + wi
            spectrum[k] = Float(xr * xr + xi * xi)
        }
        return spectrum
    }
}

// MARK: - Windowing and loudness, in plain Swift on every platform

nonisolated enum Signal {

    /// A periodic Hann window: `0.5·(1 − cos(2πn/N))`, matching vDSP's
    /// `.hanningDenormalized`.
    static func hannWindow(count: Int) -> [Float] {
        (0..<count).map { n in
            Float(0.5 * (1 - cos(2 * .pi * Double(n) / Double(count))))
        }
    }

    /// Root-mean-square of `samples`; 0 for none.
    static func rootMeanSquare(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum = 0.0
        for sample in samples { sum += Double(sample) * Double(sample) }
        return Float((sum / Double(samples.count)).squareRoot())
    }

    /// Element-wise product.
    static func multiply(_ a: [Float], _ b: [Float]) -> [Float] {
        precondition(a.count == b.count)
        return zip(a, b).map { $0 * $1 }
    }
}
