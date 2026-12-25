import Foundation
import AVFoundation
import CoreHaptics
import UIKit

final class FeedbackEngine {
    static let shared = FeedbackEngine()

    private var hapticEngine: CHHapticEngine?
    private var supportsHaptics = false
    private var lastTickTime: CFAbsoluteTime = 0

    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let playerFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var lastSoundTime: [String: CFAbsoluteTime] = [:]
    private var currentSoundMode = 1
    private var currentHapticsEnabled = true

    private init() {
        setupHaptics()
        setupAudio()
    }

    func configure(soundMode: Int, hapticsEnabled: Bool) {
        currentSoundMode = soundMode
        currentHapticsEnabled = hapticsEnabled
        applyAudioSession()
    }

    private func setupHaptics() {
        supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        guard supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.isAutoShutdownEnabled = true
            engine.isMutedForAudio = false
            try engine.start()
            hapticEngine = engine
        } catch {
            hapticEngine = nil
        }
    }

    private func restartHapticsIfNeeded() {
        guard supportsHaptics, let engine = hapticEngine else { return }
        do { try engine.start() } catch {}
    }

    private func setupAudio() {
        audioEngine.attach(playerNode)
        audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: playerFormat)
        loadBuffer("tick")
        loadBuffer("click")
        loadBuffer("shutter")
        loadBuffer("slide")
        loadBuffer("lock")
        applyAudioSession()
        do {
            try audioEngine.start()
            playerNode.play()
        } catch {
            // Audio remains optional; camera continues working.
        }
    }

    private func loadBuffer(_ name: String) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return }
        guard let file = try? AVAudioFile(forReading: url) else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: playerFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return }
        buffer.frameLength = AVAudioFrameCount(file.length)
        do {
            try file.read(into: buffer)
            buffers[name] = buffer
        } catch {}
    }

    private func applyAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            if currentSoundMode == 0 {
                try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            } else {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            }
            try session.setActive(currentSoundMode != 2, options: [])
        } catch {}
    }

    private func playWav(_ name: String, minGap: Double = 0) {
        guard currentSoundMode != 2 else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if minGap > 0, let last = lastSoundTime[name], now - last < minGap { return }
        lastSoundTime[name] = now

        applyAudioSession()
        if !audioEngine.isRunning {
            try? audioEngine.start()
        }
        guard let buffer = buffers[name] else { return }
        if !playerNode.isPlaying { playerNode.play() }
        if name == "shutter" || name == "slide" || name == "lock" {
            playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        } else {
            playerNode.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        }
    }

    func tick() {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastTickTime > 0.018 else { return }
        lastTickTime = now

        playWav("tick", minGap: 0.016)
        if currentHapticsEnabled {
            playTransient(intensity: 0.48, sharpness: 0.88)
        }
    }

    func click() {
        if currentHapticsEnabled {
            let gen = UIImpactFeedbackGenerator(style: .medium)
            gen.prepare()
            gen.impactOccurred(intensity: 0.8)
        }
        playWav("click")
    }

    func lightTap() {
        if currentHapticsEnabled {
            let gen = UISelectionFeedbackGenerator()
            gen.prepare()
            gen.selectionChanged()
        }
        playWav("tick")
    }

    func slide() {
        if currentHapticsEnabled {
            playTransient(intensity: 0.6, sharpness: 0.5)
        }
        playWav("slide")
    }

    func lockFocus() {
        if currentHapticsEnabled {
            playTransient(intensity: 0.65, sharpness: 0.65)
            scheduleDelayedTransient(after: 0.06, intensity: 0.8, sharpness: 0.85)
        }
        playWav("lock")
    }

    func shutter(soundMode: Int) {
        if currentHapticsEnabled {
            restartHapticsIfNeeded()
            playTransient(intensity: 0.95, sharpness: 0.55)
            scheduleDelayedTransient(after: 0.052, intensity: 0.8, sharpness: 0.85)
        }
        if soundMode == 1 {
            playWav("shutter")
        }
    }

    private func playTransient(intensity: Float, sharpness: Float) {
        guard currentHapticsEnabled, supportsHaptics, let engine = hapticEngine else { return }
        restartHapticsIfNeeded()
        do {
            let event = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
                ],
                relativeTime: 0
            )
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {}
    }

    private func scheduleDelayedTransient(after delay: TimeInterval, intensity: Float, sharpness: Float) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.playTransient(intensity: intensity, sharpness: sharpness)
        }
    }
}
