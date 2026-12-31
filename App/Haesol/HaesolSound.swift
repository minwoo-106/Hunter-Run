import AVFoundation
import UIKit

/// 재생 준비를 프레임 갱신에서 분리하고 같은 소리가 겹칠 때 재생기를 재사용한다.
final class HaesolSound {
    private var music: AVAudioPlayer?
    private var playingScore: HaesolScore?
    private var requestedScore: HaesolScore?
    private var bossAlert: AVAudioPlayer?
    private var resultMusic: AVAudioPlayer?
    private var duckTimer: Timer?
    private var suppressHitsUntil = 0.0
    private var requestedVolume: Float = 0.4
    private var voices: [String: AVAudioPlayer] = [:]
    private var effects: [String: [AVAudioPlayer]] = [:]
    private var last: [String: TimeInterval] = [:]
    private var sessionActive = false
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
                bossAlert?.volume = volume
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
    private let storyVoices: HaesolStoryVoices? = {
        guard let url = Bundle.main.url(forResource: "character-audio", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HaesolStoryVoices.self, from: data)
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
    func track(_ score: HaesolScore, warnOnEntry: Bool = false) {
        let volume = musicVolume
        let alertVolume = effectsVolume
        AudioWorker.shared.enqueue { [self] in
            let announce = warnOnEntry && score == .boss && requestedScore != .boss
            requestedScore = score
            if score != .boss { stopAlert() }
            if announce, alertVolume > 0, begin(), let file = url("HSBossAlert", "wav"),
               let alert = try? AVAudioPlayer(contentsOf: file) {
                alert.volume = alertVolume
                if alert.play() {
                    music?.stop()
                    playingScore = nil
                    bossAlert = alert
                    suppressHitsUntil = ProcessInfo.processInfo.systemUptime + alert.duration
                    // 정지·귀환으로 경보가 취소되면 뒤늦게 보스 음악을 시작하지 않는다.
                    Timer.scheduledTimer(withTimeInterval: alert.duration, repeats: false) { [weak self, weak alert] _ in
                        guard let self, let alert, self.bossAlert === alert else { return }
                        self.bossAlert = nil
                        self.updateMusic(volume: self.requestedVolume)
                    }
                }
            }
            updateMusic(volume: volume)
        }
    }
    private func updateMusic(volume: Float) {
        requestedVolume = volume
        if let resultMusic {
            resultMusic.volume = volume
            if resultMusic.isPlaying { return }
        }
        guard bossAlert == nil else { return }
        let volume = duckTimer == nil ? volume : volume * 0.22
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
            music?.volume = 0
            music?.play()
            music?.setVolume(volume, fadeDuration: 0.32)
        } else if music?.volume != volume {
            music?.setVolume(volume, fadeDuration: 0.1)
        }
    }
    // 결과 음악은 효과음이 아닌 배경음 설정을 따른다. 재진입하면 이전 예약은 무효가 된다.
    func result(won: Bool) {
        let volume = musicVolume
        guard volume > 0 else { return }
        AudioWorker.shared.enqueue { [self] in
            guard !AVAudioSession.sharedInstance().isOtherAudioPlaying, begin(),
                  let file = url(won ? "HSVictory" : "HSRetreat", "wav"),
                  let player = try? AVAudioPlayer(contentsOf: file) else { return }
            player.volume = volume
            guard player.play() else { return }
            music?.pause()
            resultMusic = player
            Timer.scheduledTimer(withTimeInterval: player.duration + 0.05, repeats: false) { [weak self, weak player] _ in
                guard let self, let player, self.resultMusic === player else { return }
                self.resultMusic = nil
                self.updateMusic(volume: self.requestedVolume)
            }
        }
    }

    private func duckForSun(duration: TimeInterval) {
        duckTimer?.invalidate()
        music?.setVolume(requestedVolume * 0.22, fadeDuration: 0.09)
        duckTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.duckTimer = nil
            self.music?.setVolume(self.requestedVolume, fadeDuration: 0.65)
        }
    }

    func effect(_ key: String) {
        let volume = effectsVolume
        guard volume > 0 else { return }
        AudioWorker.shared.enqueue { [self] in
            let now = ProcessInfo.processInfo.systemUptime
            let (minimumInterval, voiceLimit): (TimeInterval, Int)
            let impact = key.hasPrefix("HSFall") || ["HSHit","HSCrit","HSHorde","HSFieldCoin"].contains(key)
            if impact && (now < suppressHitsUntil || now - (last["contact"] ?? -1) < 0.102) { return }
            switch key {
            case "HSFieldCoin", "HSHorde": (minimumInterval, voiceLimit) = (0.29, 1)
            case "HSHit", "HSCrit", "HSHurt": (minimumInterval, voiceLimit) = (0.17, 2)
            case _ where key.hasPrefix("HSBoss"): (minimumInterval, voiceLimit) = (0.15, 2)
            case "HSMeteorImpact": (minimumInterval, voiceLimit) = (0.025, 7)
            default: (minimumInterval, voiceLimit) = (HaesolSkillAudio.burstInterval(key) ?? 0.095, 2)
            }
            guard now - (last[key] ?? -1) > minimumInterval, begin() else { return }
            var pool = effects[key] ?? []
            let player: AVAudioPlayer
            if let idle = pool.first(where: { !$0.isPlaying }) { player = idle }
            else if pool.count < voiceLimit, let url = url(key, "wav"), let p = try? AVAudioPlayer(contentsOf: url) {
                player = p; pool.append(p); effects[key] = pool
            } else { return }
            player.currentTime = 0; player.volume = volume
            guard player.play() else { return }
            last[key] = now
            if impact { last["contact"] = now }
            if key == "HSSunCharge" || key == "HSSunrise" {
                suppressHitsUntil = now + (key == "HSSunCharge" ? 0.5 : 1.3)
                duckForSun(duration: key == "HSSunCharge" ? 1.1 : 2.55)
            } else if key.hasPrefix("HSBoss") || key == "HSCollapse" {
                suppressHitsUntil = max(suppressHitsUntil, now + 0.32)
            }
        }
    }
    func speak(_ line: HaesolLine) {
        let volume = voiceVolume
        let recording = storyVoices?.recording(for: line)
        AudioWorker.shared.enqueue { [self] in
            stopVoice()
            guard volume > 0, let recording else { return }
            playVoice(recording, volume: volume)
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
    private func stopAlert() {
        bossAlert?.stop()
        bossAlert = nil
    }
    private func stopCues() {
        duckTimer?.invalidate()
        duckTimer = nil
        suppressHitsUntil = 0
        resultMusic?.stop()
        resultMusic = nil
        last.removeAll(keepingCapacity: true)
        stopAlert()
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
