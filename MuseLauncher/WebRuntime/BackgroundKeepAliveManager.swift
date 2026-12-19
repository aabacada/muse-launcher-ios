import Foundation
import AVFoundation
import UIKit

/// Standard iOS background protection (`beginBackgroundTask`) plus optional opt-in
/// silent audio loop keep-alive for L3 auto-approve / active task monitoring.
public final class BackgroundKeepAliveManager {
    public static let shared = BackgroundKeepAliveManager()

    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var audioPlayer: AVAudioPlayer?
    public private(set) var isKeepAliveRunning = false

    private init() {}

    public func beginShortBackgroundTask(name: String = "MuseLauncherWork") {
        endShortBackgroundTask()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.endShortBackgroundTask()
        }
    }

    public func endShortBackgroundTask() {
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }

    public func updateKeepAlive(enabled: Bool, shouldKeepActive: Bool) {
        if enabled && shouldKeepActive {
            startSilentAudioLoop()
        } else {
            stopSilentAudioLoop()
        }
    }

    private func startSilentAudioLoop() {
        guard !isKeepAliveRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        let wavData = Self.makeSilentWavData(durationSeconds: 1.0, sampleRate: 8000)
        do {
            let player = try AVAudioPlayer(data: wavData)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            player.play()
            audioPlayer = player
            isKeepAliveRunning = true
        } catch {
            isKeepAliveRunning = false
        }
    }

    private func stopSilentAudioLoop() {
        audioPlayer?.stop()
        audioPlayer = nil
        isKeepAliveRunning = false
    }

    private static func makeSilentWavData(durationSeconds: Double, sampleRate: UInt32) -> Data {
        let numSamples = UInt32(durationSeconds * Double(sampleRate))
        let dataSize = numSamples * 2
        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.append(littleEndian: UInt32(36 + dataSize))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1)) // PCM
        data.append(littleEndian: UInt16(1)) // mono
        data.append(littleEndian: sampleRate)
        data.append(littleEndian: sampleRate * 2)
        data.append(littleEndian: UInt16(2))
        data.append(littleEndian: UInt16(16))
        data.append(contentsOf: "data".utf8)
        data.append(littleEndian: dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
