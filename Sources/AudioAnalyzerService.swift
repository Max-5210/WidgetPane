import Foundation
import AppKit
import Combine
import ScreenCaptureKit
import Accelerate
import CoreMedia
import CoreGraphics
import AVFoundation

enum AudioCaptureStatus: Equatable, Sendable {
    case idle
    case capturing
    case permissionFallback
}

@MainActor
final class AudioAnalyzerService: NSObject, ObservableObject {
    /// Updated at 60fps for isolated equalizer `TimelineView` readers without triggering
    /// app-wide SwiftUI `objectWillChange` invalidations on parent widget containers.
    private(set) var spectrum: [Float]
    @Published private(set) var status: AudioCaptureStatus = .idle {
        didSet {
            if oldValue != status {
                DiagnosticsLogger.shared.log("AUDIO", "AudioAnalyzer status -> \(status) (screenCaptureAccess=\(CGPreflightScreenCaptureAccess()))")
            }
        }
    }

    var isUsingFallback: Bool { status == .permissionFallback }
    var hasScreenCaptureAccess: Bool { CGPreflightScreenCaptureAccess() }

    private var stream: SCStream?
    private let audioQueue = DispatchQueue(label: "com.widgetpane.audio.fft", qos: .userInteractive)
    private let dsp = AudioDSPProcessor()
    private var outputAdapter: AudioStreamOutputAdapter?
    private var displayTimer: Timer?
    private var startTask: Task<Void, Never>?
    private var activeObserver: NSObjectProtocol?

    private var desiredEnabled = false
    private var desiredPlaying = false
    private var currentSensitivity: VisualizerSensitivity = .balanced
    private var currentBarCount: VisualizerBarCount = .standard
    private var fallbackPhase: Double = 0
    private var hasAudioPermissionDenied = false
    private var isShuttingDown = false

    override init() {
        self.spectrum = Array(repeating: 0, count: VisualizerBarCount.standard.rawValue)
        super.init()

        // Re-check TCC permission cleanly whenever the user switches back from System Settings
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isShuttingDown else { return }
                if self.hasAudioPermissionDenied && CGPreflightScreenCaptureAccess() {
                    self.hasAudioPermissionDenied = false
                    if self.desiredEnabled && self.desiredPlaying && self.stream == nil && self.startTask == nil {
                        self.startCapture()
                    }
                }
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    func configure(sensitivity: VisualizerSensitivity, barCount: VisualizerBarCount) {
        currentSensitivity = sensitivity
        let barCountChanged = barCount != currentBarCount
        currentBarCount = barCount
        if barCountChanged {
            spectrum = Array(repeating: 0, count: barCount.rawValue)
        }
        dsp.updateConfig(sensitivity: sensitivity, barCount: barCount.rawValue)
    }

    func updateDesiredState(enabled: Bool, isPlaying: Bool) {
        guard !isShuttingDown else { return }
        desiredEnabled = enabled
        desiredPlaying = isPlaying

        if enabled && isPlaying {
            startDisplayTimer()
            if stream == nil && startTask == nil {
                // CRITICAL: Check preflight BEFORE calling SCShareableContent so macOS never loops prompts!
                guard CGPreflightScreenCaptureAccess() else {
                    hasAudioPermissionDenied = true
                    status = .permissionFallback
                    return
                }
                hasAudioPermissionDenied = false
                startCapture()
            }
        } else {
            stopCapture()
            if !enabled {
                stopDisplayTimer()
                spectrum = Array(repeating: 0, count: currentBarCount.rawValue)
                status = .idle
            } else {
                // Keep display timer briefly so bars decay gracefully to flat baseline
                startDisplayTimer()
                status = .idle
            }
        }
    }

    /// Triggered ONLY by explicit user click on "Grant" in Permissions UI.
    func requestPermissionAndRetry() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        hasAudioPermissionDenied = false
        if desiredEnabled && desiredPlaying && CGPreflightScreenCaptureAccess() {
            startCapture()
        }
    }

    func shutdown() {
        isShuttingDown = true
        stopCapture()
        stopDisplayTimer()
    }

    // MARK: - ScreenCaptureKit Audio-Only Capture

    private func startCapture() {
        // Double-check preflight right before touching SCShareableContent
        guard CGPreflightScreenCaptureAccess() else {
            hasAudioPermissionDenied = true
            status = .permissionFallback
            return
        }

        startTask?.cancel()
        startTask = Task { [weak self] in
            guard let self else { return }
            defer { self.startTask = nil }

            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard !Task.isCancelled, self.desiredEnabled, self.desiredPlaying, !self.isShuttingDown else {
                    return
                }
                guard let display = content.displays.first else {
                    self.hasAudioPermissionDenied = true
                    self.status = .permissionFallback
                    return
                }

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
                config.sampleRate = 48_000
                config.channelCount = 2
                // Audio-only: minimal dummy video configuration with zero screen output handler
                config.width = 2
                config.height = 2
                config.minimumFrameInterval = CMTime(value: 10, timescale: 1)
                config.showsCursor = false
                config.queueDepth = 3

                let delegateAdapter = AudioStreamOutputAdapter(dsp: self.dsp) { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.handleStreamEnded()
                    }
                }

                let newStream = SCStream(filter: filter, configuration: config, delegate: delegateAdapter)
                try newStream.addStreamOutput(delegateAdapter, type: .audio, sampleHandlerQueue: self.audioQueue)
                try await newStream.startCapture()

                guard !Task.isCancelled, self.desiredEnabled, self.desiredPlaying, !self.isShuttingDown else {
                    try? await newStream.stopCapture()
                    return
                }

                self.stream = newStream
                self.outputAdapter = delegateAdapter
                self.hasAudioPermissionDenied = false
                self.status = .capturing
                NSLog("WidgetPane: ScreenCaptureKit audio-only FFT visualizer active (%d bars).", self.currentBarCount.rawValue)
            } catch {
                self.hasAudioPermissionDenied = true
                self.status = .permissionFallback
                NSLog("WidgetPane: ScreenCaptureKit audio capture unavailable (%@); using graceful fallback.", error.localizedDescription)
            }
        }
    }

    private func stopCapture() {
        startTask?.cancel()
        startTask = nil

        if let existing = stream {
            stream = nil
            outputAdapter = nil
            Task {
                try? await existing.stopCapture()
            }
        }
    }

    private func handleStreamEnded() {
        stream = nil
        outputAdapter = nil
        if desiredEnabled && desiredPlaying && !isShuttingDown {
            status = .permissionFallback
        } else {
            status = .idle
        }
    }

    // MARK: - 60fps Display Sync Timer

    private func startDisplayTimer() {
        guard displayTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onDisplayTick()
            }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        displayTimer = timer
    }

    private func stopDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    private func onDisplayTick() {
        let count = currentBarCount.rawValue
        let shouldAnimate = desiredEnabled && desiredPlaying

        if !shouldAnimate {
            // Smoothly decay bars to flat baseline, then turn off timer to save CPU/battery
            let decay = currentSensitivity.decayRate
            var updated = spectrum.count == count ? spectrum : Array(repeating: 0, count: count)
            var anyActive = false
            for i in 0..<count {
                let next = updated[i] * (1.0 - decay * 1.15)
                if next > 0.006 {
                    updated[i] = next
                    anyActive = true
                } else {
                    updated[i] = 0
                }
            }
            spectrum = updated
            if !anyActive {
                stopDisplayTimer()
            }
            return
        }

        if status == .capturing {
            let latest = dsp.latestSpectrum(expectedCount: count)
            spectrum = latest
        } else {
            // Graceful fallback animation when Screen & System Audio permission isn't granted yet
            fallbackPhase += 1.0 / 60.0
            let gain = currentSensitivity.gain
            var bars = Array(repeating: Float(0), count: count)
            for i in 0..<count {
                let idx = Double(i)
                let centerDist = abs(idx - Double(count - 1) / 2.0) / max(1.0, Double(count) / 2.0)
                let envelope = 1.0 - centerDist * 0.36
                let w1 = sin(fallbackPhase * 5.0 + idx * 0.72)
                let w2 = sin(fallbackPhase * 8.4 + idx * 1.48 + 0.9)
                let w3 = cos(fallbackPhase * 3.0 + idx * 0.44)
                let norm = Float((w1 * 0.46 + w2 * 0.32 + w3 * 0.22) * 0.5 + 0.5)
                bars[i] = min(1.0, max(0.05, pow(norm, 1.2) * Float(envelope) * min(1.35, max(0.65, gain))))
            }
            spectrum = bars
        }
    }
}

// MARK: - SCStream Output Adapter

private final class AudioStreamOutputAdapter: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let dsp: AudioDSPProcessor
    private let onError: @Sendable () -> Void

    init(dsp: AudioDSPProcessor, onError: @escaping @Sendable () -> Void) {
        self.dsp = dsp
        self.onError = onError
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        dsp.process(sampleBuffer: sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("WidgetPane: SCStream stopped with error: %@", error.localizedDescription)
        onError()
    }
}

// MARK: - Accelerate (vDSP) Logarithmic FFT Processor

private final class AudioDSPProcessor: @unchecked Sendable {
    private let fftSize = 2048
    private let log2n: vDSP_Length = 11 // 2^11 = 2048
    private let halfSize = 1024

    private let fftSetup: FFTSetup?
    private var window: [Float]
    private var ringBuffer: [Float]
    private var ringWriteIndex = 0
    private var samplesAccumulated = 0
    private var windowedBuffer: [Float]
    private var realPart: [Float]
    private var imagPart: [Float]
    private var magnitudes: [Float]

    private let lock = NSLock()
    private var smoothedBars: [Float]
    private var targetBarCount: Int = VisualizerBarCount.standard.rawValue
    private var gain: Float = VisualizerSensitivity.balanced.gain
    private var attackRate: Float = VisualizerSensitivity.balanced.attackRate
    private var decayRate: Float = VisualizerSensitivity.balanced.decayRate
    private var sampleRate: Float = 48_000

    init() {
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&self.window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        self.ringBuffer = [Float](repeating: 0, count: fftSize)
        self.windowedBuffer = [Float](repeating: 0, count: fftSize)
        self.realPart = [Float](repeating: 0, count: halfSize)
        self.imagPart = [Float](repeating: 0, count: halfSize)
        self.magnitudes = [Float](repeating: 0, count: halfSize)
        self.smoothedBars = [Float](repeating: 0, count: VisualizerBarCount.standard.rawValue)
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    func updateConfig(sensitivity: VisualizerSensitivity, barCount: Int) {
        lock.lock()
        gain = sensitivity.gain
        attackRate = sensitivity.attackRate
        decayRate = sensitivity.decayRate
        if targetBarCount != barCount {
            targetBarCount = barCount
            smoothedBars = [Float](repeating: 0, count: barCount)
        }
        lock.unlock()
    }

    func latestSpectrum(expectedCount: Int) -> [Float] {
        lock.lock()
        let copy = smoothedBars
        lock.unlock()
        if copy.count == expectedCount {
            return copy
        }
        return [Float](repeating: 0, count: expectedCount)
    }

    func process(sampleBuffer: CMSampleBuffer) {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return
        }
        let asbd = asbdPtr.pointee
        if asbd.mSampleRate > 1000 {
            sampleRate = Float(asbd.mSampleRate)
        }

        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return }

        let channelCount = Int(max(1, asbd.mChannelsPerFrame))
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let bytesPerSample = Int(asbd.mBitsPerChannel) / 8
        guard isFloat && bytesPerSample == 4 else { return }

        let bufferListSize = MemoryLayout<AudioBufferList>.size
            + max(0, (isNonInterleaved ? channelCount : 1) - 1) * MemoryLayout<AudioBuffer>.size
        let rawList = UnsafeMutableRawPointer.allocate(
            byteCount: bufferListSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawList.deallocate() }
        let ablPtr = rawList.bindMemory(to: AudioBufferList.self, capacity: 1)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: bufferListSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        guard !buffers.isEmpty else { return }

        // Mix stereo/multi-channel Float32 PCM cleanly into mono circular ring buffer
        if isNonInterleaved {
            let numBufs = buffers.count
            let inv = 1.0 / Float(numBufs)
            for i in 0..<frameCount {
                var sum: Float = 0
                for b in 0..<numBufs {
                    guard let data = buffers[b].mData else { continue }
                    let samples = data.assumingMemoryBound(to: Float.self)
                    let maxIdx = Int(buffers[b].mDataByteSize) / 4
                    if i < maxIdx {
                        sum += samples[i]
                    }
                }
                appendSample(sum * inv)
            }
        } else if let data = buffers[0].mData {
            let samples = data.assumingMemoryBound(to: Float.self)
            let maxSamples = Int(buffers[0].mDataByteSize) / 4
            let inv = 1.0 / Float(channelCount)
            for i in 0..<frameCount {
                var sum: Float = 0
                let base = i * channelCount
                guard base + channelCount <= maxSamples else { break }
                for c in 0..<channelCount {
                    sum += samples[base + c]
                }
                appendSample(sum * inv)
            }
        }

        // Compute FFT once we have accumulated at least one frame chunk
        if samplesAccumulated >= 512 {
            samplesAccumulated = 0
            computeFFTAndBin()
        }
    }

    private func appendSample(_ sample: Float) {
        ringBuffer[ringWriteIndex] = sample
        ringWriteIndex = (ringWriteIndex + 1) % fftSize
        samplesAccumulated += 1
    }

    private func computeFFTAndBin() {
        guard let fftSetup else { return }

        // Linearize ring buffer oldest -> newest and apply Hann window
        let tailCount = fftSize - ringWriteIndex
        windowedBuffer.withUnsafeMutableBufferPointer { dst in
            ringBuffer.withUnsafeBufferPointer { src in
                dst.baseAddress!.update(from: src.baseAddress! + ringWriteIndex, count: tailCount)
                (dst.baseAddress! + tailCount).update(from: src.baseAddress!, count: ringWriteIndex)
            }
        }
        vDSP_vmul(windowedBuffer, 1, window, 1, &windowedBuffer, 1, vDSP_Length(fftSize))

        // Pack into split complex and run real forward FFT
        realPart.withUnsafeMutableBufferPointer { rPtr in
            imagPart.withUnsafeMutableBufferPointer { iPtr in
                var splitComplex = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                windowedBuffer.withUnsafeBufferPointer { winPtr in
                    winPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfSize) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(halfSize))
                    }
                }
                vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))

                // Squared magnitudes -> linear magnitudes
                vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(halfSize))
            }
        }

        // Scale magnitudes for FFT size
        var scale = 1.0 / Float(fftSize * fftSize)
        vDSP_vsmul(magnitudes, 1, &scale, &magnitudes, 1, vDSP_Length(halfSize))

        // Convert to dB with gentle floor/ceiling normalization
        var reference: Float = 1.0
        var dB = [Float](repeating: -90, count: halfSize)
        vDSP_vdbcon(magnitudes, 1, &reference, &dB, 1, vDSP_Length(halfSize), 0)

        lock.lock()
        let barCount = targetBarCount
        let localGain = gain
        let localAttack = attackRate
        let localDecay = decayRate
        lock.unlock()

        // Logarithmic band mapping: sub-bass (40 Hz) on left -> crisp highs (14 kHz) on right
        let minFreq: Float = 40.0
        let maxFreq: Float = min(14_000.0, sampleRate * 0.45)
        let logMin = log10(minFreq)
        let logMax = log10(maxFreq)
        let freqPerBin = sampleRate / Float(fftSize)

        let minDb: Float = -68.0
        let maxDb: Float = -14.0
        let dbRange = maxDb - minDb

        var newBars = [Float](repeating: 0, count: barCount)

        for i in 0..<barCount {
            let f0 = pow(10.0, logMin + (logMax - logMin) * (Float(i) / Float(barCount)))
            let f1 = pow(10.0, logMin + (logMax - logMin) * (Float(i + 1) / Float(barCount)))

            let binStartF = f0 / freqPerBin
            let binEndF = f1 / freqPerBin
            let binStart = max(1, min(halfSize - 1, Int(floor(binStartF))))
            let binEnd = max(binStart, min(halfSize - 1, Int(ceil(binEndF))))

            // Blend peak & mean for punchy kicks + smooth vocals
            var peak: Float = minDb
            var sum: Float = 0
            let count = binEnd - binStart + 1
            for b in binStart...binEnd {
                let v = dB[b]
                if v > peak { peak = v }
                sum += v
            }
            let avg = sum / Float(count)
            let blended = peak * 0.65 + avg * 0.35

            // Gentle pink-noise tilt compensation so mids & highs dance energetically
            let centerFreq = sqrt(f0 * f1)
            let tiltBoostDb = max(0, log2(centerFreq / 220.0)) * 2.8
            let normalized = ((blended + tiltBoostDb) - minDb) / dbRange
            let shaped = pow(max(0, min(1.5, normalized)), 1.35) * localGain
            newBars[i] = min(1.0, max(0.0, shaped))
        }

        // Apply asymmetric attack/decay smoothing
        lock.lock()
        if smoothedBars.count != barCount {
            smoothedBars = [Float](repeating: 0, count: barCount)
        }
        for i in 0..<barCount {
            let target = newBars[i]
            let current = smoothedBars[i]
            let alpha = target > current ? localAttack : localDecay
            smoothedBars[i] = current + (target - current) * alpha
        }
        lock.unlock()
    }
}
