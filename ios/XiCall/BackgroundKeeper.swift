import AVFoundation
import Combine
import Foundation

/// Plays a silent loop with the audio background mode so the app keeps
/// polling while it is in the background, and can pop a local notification
/// the moment a reply arrives.
final class BackgroundKeeper: ObservableObject {
    static let shared = BackgroundKeeper()
    private var player: AVAudioPlayer?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            guard let url = Bundle.main.url(forResource: "silence", withExtension: "wav") else {
                print("BackgroundKeeper: silence.wav missing")
                return
            }
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = -1
            p.volume = 0.001
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            print("BackgroundKeeper start failed: \(error)")
        }
    }

    /// 录完音之后音频会话被切到 playAndRecord，这里把它切回来并重新起静音循环。
    func reactivate() {
        player?.stop()
        player = nil
        started = false
        start()
    }
}
