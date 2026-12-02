import AVFoundation
import UIKit

/// 재생 준비를 프레임 갱신에서 분리하고 같은 소리가 겹칠 때 재생기를 재사용한다.
final class HaesolSound {
    private var music: AVAudioPlayer?
    private var musicKey = ""
    private var voices: [String: AVAudioPlayer] = [:]
    private var effects: [String: [AVAudioPlayer]] = [:]
    private var last: [String: TimeInterval] = [:]
    private var sessionActive = false
    var musicVolume: Float = 0.4
    var effectsVolume: Float = 0.55
    var voiceVolume: Float = 0.75
    private struct Catalog: Decodable {
        struct Clip: Decodable { let key: String; let text: String; let role: String }
        let clips: [Clip]
    }
    private let clips: [Catalog.Clip] = {
        guard let url = Bundle.main.url(forResource: "character-audio", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode(Catalog.self, from: data).clips) ?? []
    }()
    private func url(_ key: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: key, withExtension: ext)
            ?? Bundle.main.url(forResource: key, withExtension: ext, subdirectory: "CharacterAudio")
    }
    private func begin() -> Bool {
        if sessionActive { return true }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default)
            try session.setActive(true)
            sessionActive = true
            return true
        } catch { return false }
    }
    func track(special: Bool) {
        let key = special ? "HSMusicRank" : "HSMusicPatrol"
        let volume = musicVolume
        AudioWorker.shared.enqueue { [self] in
            guard volume > 0, !AVAudioSession.sharedInstance().isOtherAudioPlaying, begin() else { music?.pause(); return }
            if key != musicKey || music == nil {
                guard let url = url(key, "m4a"), let p = try? AVAudioPlayer(contentsOf: url) else { return }
                music?.stop(); music = p; musicKey = key; p.numberOfLoops = -1
            }
            music?.volume = volume
            if music?.isPlaying != true { music?.play() }
        }
    }
    func effect(_ key: String) {
        let volume = effectsVolume
        guard volume > 0 else { return }
        AudioWorker.shared.enqueue { [self] in
            let now = ProcessInfo.processInfo.systemUptime
            let (minimumInterval, voiceLimit): (TimeInterval, Int)
            switch key {
            case "HSMeteorImpact": (minimumInterval, voiceLimit) = (0.025, 7)
            case "HSSolarCut": (minimumInterval, voiceLimit) = (0.045, 4)
            default: (minimumInterval, voiceLimit) = (0.095, 2)
            }
            guard now - (last[key] ?? -1) > minimumInterval, begin() else { return }
            var pool = effects[key] ?? []
            let player: AVAudioPlayer
            if let idle = pool.first(where: { !$0.isPlaying }) { player = idle }
            else if pool.count < voiceLimit, let url = url(key, "wav"), let p = try? AVAudioPlayer(contentsOf: url) {
                player = p; pool.append(p); effects[key] = pool
            } else { return }
            player.currentTime = 0; player.volume = volume
            if player.play() { last[key] = now }
        }
    }
    func speak(_ line: HaesolLine) {
        let volume = voiceVolume
        let key = (line.speaker.contains("해솔") && volume > 0) ? clips.first { $0.role == "haesol" && $0.text == line.text }?.key : nil
        AudioWorker.shared.enqueue { [self] in
            for player in voices.values where player.isPlaying { player.stop() }
            guard let key, let url = url(key, "wav"), begin() else { return }
            if voices[key] == nil { voices[key] = try? AVAudioPlayer(contentsOf: url) }
            voices[key]?.currentTime = 0; voices[key]?.volume = volume; voices[key]?.play()
        }
    }
    func quiet() {
        AudioWorker.shared.enqueue { [self] in
            music?.pause()
            for p in effects.values.flatMap({ $0 }) { p.stop() }
            for p in voices.values { p.stop() }
            if sessionActive {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                sessionActive = false
            }
        }
    }
}
