import AVFoundation
import UIKit

/// 재생 준비를 프레임 갱신에서 분리하고 같은 소리가 겹칠 때 재생기를 재사용한다.
final class HaesolSound {
    private var music: AVAudioPlayer?
    private var playingScore: HaesolScore?
    private var requestedScore: HaesolScore?
    private var voices: [String: AVAudioPlayer] = [:]
    private var effects: [String: [AVAudioPlayer]] = [:]
    private var last: [String: TimeInterval] = [:]
    private var sessionActive = false
    private var nextReaction = 0.0
    var musicVolume: Float = 0.4 {
        didSet {
            let volume = musicVolume
            AudioWorker.shared.enqueue { [self] in updateMusic(volume: volume) }
        }
    }
    var effectsVolume: Float = 0.55 {
        didSet {
            let volume = effectsVolume
            AudioWorker.shared.enqueue { [self] in
                for pool in effects.values {
                    for player in pool where player.isPlaying { player.volume = volume }
                }
            }
        }
    }
    var voiceVolume: Float = 0.75 {
        didSet {
            let volume = voiceVolume
            AudioWorker.shared.enqueue { [self] in
                for player in voices.values where player.isPlaying { player.volume = volume }
            }
        }
    }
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
        guard !AudioEnvironment.silentUITest else { return false }
        if sessionActive { return true }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default)
            try session.setActive(true)
            sessionActive = true
            return true
        } catch { return false }
    }
    func track(_ score: HaesolScore) {
        let volume = musicVolume
        AudioWorker.shared.enqueue { [self] in
            requestedScore = score
            updateMusic(volume: volume)
        }
    }
    private func updateMusic(volume: Float) {
        guard let score = requestedScore, volume > 0,
              !AVAudioSession.sharedInstance().isOtherAudioPlaying, begin() else { music?.pause(); return }
        if score != playingScore || music == nil {
            guard let file = url(score.rawValue, "m4a"), let player = try? AVAudioPlayer(contentsOf: file) else {
                music?.pause()
                return
            }
            music?.stop()
            music = player
            playingScore = score
            player.numberOfLoops = -1
            player.volume = 0
            player.play()
            player.setVolume(volume, fadeDuration: 0.32)
        } else if music?.isPlaying != true {
            music?.volume = volume
            music?.play()
        } else if music?.volume != volume {
            music?.setVolume(volume, fadeDuration: 0.1)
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
    func speak(_ line: HaesolLine, staging: HaesolStaging? = nil) {
        let volume = voiceVolume
        let exact = clips.first { $0.role == "haesol" && line.speaker == "해솔" && $0.text == line.text }?.key
        let reaction = HaesolVoiceCue.reaction(to: line, staging: staging)
        AudioWorker.shared.enqueue { [self] in
            stopVoice()
            guard volume > 0 else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let exact {
                playVoice(exact, volume: volume)
                nextReaction = now + 3
            } else if let reaction, now >= nextReaction {
                playVoice(reaction.rawValue, volume: volume)
                nextReaction = now + 5
            }
        }
    }
    func vocal(_ cue: HaesolVoiceCue) {
        let volume = voiceVolume
        guard volume > 0 else { return }
        AudioWorker.shared.enqueue { [self] in
            stopVoice()
            playVoice(cue.rawValue, volume: volume)
        }
    }
    private func playVoice(_ key: String, volume: Float) {
        guard begin() else { return }
        if voices[key] == nil, let file = url(key, "wav") {
            voices[key] = try? AVAudioPlayer(contentsOf: file)
        }
        voices[key]?.currentTime = 0
        voices[key]?.volume = volume
        voices[key]?.play()
    }
    private func stopVoice() {
        for player in voices.values where player.isPlaying { player.stop() }
    }
    private func stopCues() {
        stopVoice()
        for pool in effects.values {
            for player in pool where player.isPlaying { player.stop() }
        }
    }
    func finishPage() { AudioWorker.shared.enqueue { [self] in stopVoice() } }
    func changeScene() { AudioWorker.shared.enqueue { [self] in stopCues() } }
    func quiet() {
        AudioWorker.shared.enqueue { [self] in
            requestedScore = nil
            music?.pause()
            stopCues()
            if sessionActive {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                sessionActive = false
            }
        }
    }
}
