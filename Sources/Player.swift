import AVFoundation
import MediaPlayer

final class Player: ObservableObject {
    static let exts = ["mp3", "m4a", "aac", "flac", "wav", "aiff"]
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    @Published var tracks: [String] = []
    @Published var playlists: [String: [String]] = UserDefaults.standard.dictionary(forKey: "pl") as? [String: [String]] ?? [:] {
        didSet { UserDefaults.standard.set(playlists, forKey: "pl") }
    }
    @Published var queue: [String] = []
    @Published var index = 0
    @Published var playing = false
    @Published var time = 0.0
    @Published var duration = 0.0
    @Published var lyrics: [(at: Double, text: String)] = []
    @Published var gains: [Float] = Array(repeating: 0, count: 6) {
        didSet { for (i, g) in gains.enumerated() { eq.bands[i].gain = g } }
    }
    var current: String? { queue.indices.contains(index) ? queue[index] : nil }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 6)
    private var file: AVAudioFile?
    private var offset = 0.0
    private var generation = 0

    init() {
        for (i, f) in [60, 150, 400, 1000, 2400, 15000].enumerated() {
            let b = eq.bands[i]
            b.filterType = .parametric; b.frequency = Float(f); b.bandwidth = 1; b.bypass = false
        }
        engine.attach(node); engine.attach(eq)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        setupRemote()
        reload()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in self?.pause() }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let r = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if r == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
        }
    }

    func reload() {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: docs.path)) ?? []
        tracks = all.filter { Self.exts.contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
    }

    func importFiles(_ urls: [URL]) {
        for u in urls {
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            let ext = u.pathExtension.lowercased()
            if Self.exts.contains(ext) || ext == "lrc" {
                try? FileManager.default.copyItem(at: u, to: docs.appendingPathComponent(u.lastPathComponent))
            }
        }
        reload()
        if let c = current { loadLyrics(c) }
    }

    func play(_ list: [String], at i: Int) { queue = list; start(i) }
    func addToQueue(_ t: String) { queue.append(t); if queue.count == 1 { start(0) } }
    func shuffle() {
        guard queue.count > index + 1 else { return }
        queue.replaceSubrange((index + 1)..., with: queue[(index + 1)...].shuffled())
    }
    func next() { if index + 1 < queue.count { start(index + 1) } else { pause(); seek(0) } }
    func previous() { if time > 3 || index == 0 { seek(0) } else { start(index - 1) } }
    func toggle() { playing ? pause() : resume() }

    private func start(_ i: Int) {
        guard queue.indices.contains(i) else { return }
        halt()
        index = i; offset = 0; time = 0
        guard let f = try? AVAudioFile(forReading: docs.appendingPathComponent(queue[i])) else {
            file = nil; playing = false; return
        }
        file = f
        duration = Double(f.length) / f.processingFormat.sampleRate
        engine.connect(node, to: eq, format: f.processingFormat)
        engine.connect(eq, to: engine.mainMixerNode, format: f.processingFormat)
        loadLyrics(queue[i])
        resume()
    }

    private func halt() { generation += 1; node.stop() }

    func pause() {
        guard playing else { return }
        tick(); offset = time; playing = false
        halt(); engine.pause(); publish()
    }

    func resume() {
        guard let f = file else { return }
        halt()
        let rate = f.processingFormat.sampleRate
        let from = AVAudioFramePosition(offset * rate)
        guard from < f.length else { next(); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        do { try engine.start() } catch { playing = false; return }
        let g = generation
        node.scheduleSegment(f, startingFrame: from, frameCount: AVAudioFrameCount(f.length - from), at: nil,
                             completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { if let s = self, g == s.generation { s.next() } }
        }
        node.play(); playing = true; time = offset; publish()
    }

    func seek(_ t: Double) {
        offset = max(0, min(t, duration)); time = offset
        if playing { resume() } else { publish() }
    }

    private func tick() {
        guard playing, let r = node.lastRenderTime, let p = node.playerTime(forNodeTime: r) else { return }
        time = min(duration, offset + Double(p.sampleTime) / p.sampleRate)
    }

    private func loadLyrics(_ track: String) {
        let url = docs.appendingPathComponent((track as NSString).deletingPathExtension + ".lrc")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        lyrics = text.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.first == "[", let end = line.firstIndex(of: "]") else { return nil }
            let p = line[line.index(after: line.startIndex)..<end].split(separator: ":")
            guard p.count == 2, let m = Double(p[0]), let s = Double(p[1]) else { return nil }
            return (m * 60 + s, String(line[line.index(after: end)...]))
        }
    }

    private func publish() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: ((current ?? "") as NSString).deletingPathExtension,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
    }

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(e.positionTime); return .success
        }
    }
}
