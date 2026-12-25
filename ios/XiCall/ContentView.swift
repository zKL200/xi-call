import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation

struct ChatMessage: Identifiable, Codable {
    var id = UUID()
    var mine: Bool
    var text: String
    var imageData: Data? = nil
    var audioSec: Double? = nil
    var ts: Date? = nil
    var voice: Bool? = nil
    var voiceSec: Double? = nil
    var jobId: String? = nil
}

struct ContentView: View {
    @AppStorage("server") private var server: String = "http://192.168.31.20:8787"
    @State private var messages: [ChatMessage] = []
    @State private var draft: String = ""
    @State private var sending = false
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    // 图片
    @State private var pickerItem: PhotosPickerItem? = nil
    // 语音
    @State private var recorder: AVAudioRecorder? = nil
    @State private var recording = false
    @State private var recordURL: URL? = nil
    // 壁纸
    @State private var wallImage: UIImage? = nil
    @State private var wallPicker: PhotosPickerItem? = nil
    // 回复语音
    @State private var replyPlayer: AVAudioPlayer? = nil
    @State private var transcriptShown: Set<UUID> = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(messages.enumerated()), id: \.element.id) { idx, m in
                                if idx == 0 || needsTime(idx) {
                                    timeLabel(m.ts)
                                }
                                bubble(m).id(m.id)
                            }
                            if sending {
                                HStack {
                                    Text("汐 正在输入…")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .id("typing")
                            }
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) { _, _ in
                        withAnimation {
                            proxy.scrollTo(messages.last?.id, anchor: .bottom)
                        }
                    }
                }

                HStack(alignment: .bottom, spacing: 8) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Image(systemName: "photo")
                            .font(.title3)
                    }
                    .onChange(of: pickerItem) { _, item in
                        Task { await pickPhoto(item) }
                    }

                    Button {
                        toggleRecord()
                    } label: {
                        Image(systemName: recording ? "stop.circle.fill" : "mic")
                            .font(.title3)
                            .foregroundStyle(recording ? .red : .primary)
                    }
                    .disabled(sending)

                    TextField("跟汐说点什么…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                    Button("发") { send() }
                        .buttonStyle(.borderedProminent)
                        .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(10)
            }
            .background {
                GeometryReader { geo in
                    ZStack {
                        if let w = wallImage ?? UIImage(named: "XiSelf") {
                            Image(uiImage: w)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                            Color.black.opacity(0.35)
                        } else {
                            Color(.systemBackground)
                        }
                    }
                }
                .ignoresSafeArea()
            }
            .navigationTitle("汐")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("设置") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    Form {
                        Section("服务器") {
                            TextField("http://192.168.x.x:8787", text: $server)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                        }
                        Section("壁纸") {
                            PhotosPicker(selection: $wallPicker, matching: .images) {
                                Text("选一张照片当壁纸")
                            }
                            .onChange(of: wallPicker) { _, item in
                                Task { await pickWall(item) }
                            }
                            if wallImage != nil {
                                Button("清除壁纸") { clearWall() }
                                    .foregroundStyle(.red)
                            }
                        }
                        Section {
                            Text("同一个 Wi-Fi 下，填电脑的局域网地址。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .navigationTitle("设置")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("好") { showSettings = false }
                        }
                    }
                }
            }
            .onAppear {
                loadHistory()
                loadWall()
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
                AVAudioSession.sharedInstance().requestRecordPermission { _ in }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                }
            }
        }
    }

    @ViewBuilder
    func bubble(_ m: ChatMessage) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            if m.mine { Spacer(minLength: 40) }
            if !m.mine {
                Image("XiSelf")
                    .resizable()
                    .frame(width: 30, height: 30)
                    .clipShape(Circle())
            }
            VStack(alignment: m.mine ? .trailing : .leading, spacing: 4) {
                if let d = m.imageData, let ui = UIImage(data: d) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 180, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if let sec = m.audioSec {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.caption)
                        Image(systemName: "waveform")
                            .font(.title3)
                        Text("\(max(1, Int(round(sec))))″")
                            .font(.footnote)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(m.mine ? Color(red: 0.95, green: 0.80, blue: 0.52) : Color(.secondarySystemBackground))
                    .foregroundStyle(m.mine ? Color(red: 0.18, green: 0.14, blue: 0.10) : Color.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                if m.voice == true {
                    Button {
                        playVoice(m)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.caption)
                            Image(systemName: "waveform")
                                .font(.title3)
                            Text("\(max(1, Int(round(m.voiceSec ?? 0))))″")
                                .font(.footnote)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground))
                        .foregroundStyle(Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)

                    Button(transcriptShown.contains(m.id) ? "收起文字" : "转文字") {
                        if transcriptShown.contains(m.id) {
                            transcriptShown.remove(m.id)
                        } else {
                            transcriptShown.insert(m.id)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                if m.voice != true && !m.text.isEmpty {
                    Text(m.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(m.mine ? Color(red: 0.95, green: 0.80, blue: 0.52) : Color(.secondarySystemBackground))
                        .foregroundStyle(m.mine ? Color(red: 0.18, green: 0.14, blue: 0.10) : Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .textSelection(.enabled)
                }
                if m.voice == true && transcriptShown.contains(m.id) && !m.text.isEmpty {
                    Text(m.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground))
                        .foregroundStyle(Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .textSelection(.enabled)
                }
            }
            if !m.mine { Spacer(minLength: 40) }
        }
    }

    func needsTime(_ idx: Int) -> Bool {
        if idx == 0 { return false }
        guard let cur = messages[idx].ts, let prev = messages[idx - 1].ts else { return false }
        return cur.timeIntervalSince(prev) > 300
    }

    func timeText(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        let cal = Calendar.current
        if cal.isDateInToday(d) {
            f.dateFormat = "HH:mm"
        } else if cal.isDateInYesterday(d) {
            f.dateFormat = "昨天 HH:mm"
        } else if cal.component(.year, from: d) == cal.component(.year, from: Date()) {
            f.dateFormat = "M月d日 HH:mm"
        } else {
            f.dateFormat = "yyyy年M月d日 HH:mm"
        }
        return f.string(from: d)
    }

    @ViewBuilder
    func timeLabel(_ d: Date?) -> some View {
        HStack {
            Spacer()
            Text(timeText(d))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    var baseURL: String {
        server.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 聊天记录

    func saveHistory() {
        let copies = messages.map { m -> ChatMessage in
            var c = m
            c.imageData = nil
            return c
        }
        if let d = try? JSONEncoder().encode(copies) {
            UserDefaults.standard.set(d, forKey: "history")
        }
    }

    func loadHistory() {
        if let d = UserDefaults.standard.data(forKey: "history"),
           let arr = try? JSONDecoder().decode([ChatMessage].self, from: d) {
            messages = arr
        }
    }

    // MARK: - 壁纸

    var wallURL: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return d.appendingPathComponent("wallpaper.jpg")
    }

    func loadWall() {
        if let ui = UIImage(contentsOfFile: wallURL.path) { wallImage = ui }
    }

    func saveWall(_ ui: UIImage) {
        let small = ui.xiResized(maxSide: 1800)
        if let d = small.jpegData(compressionQuality: 0.85) {
            try? d.write(to: wallURL)
            wallImage = small
        }
    }

    func clearWall() {
        try? FileManager.default.removeItem(at: wallURL)
        wallImage = nil
    }

    @MainActor
    func pickWall(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        defer { wallPicker = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        guard let ui = UIImage(data: data) else { return }
        saveWall(ui)
    }

    // MARK: - 文字 / 图片 / 语音 发送

    func send() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        draft = ""
        sendNow(text: t, image: nil, audio: nil)
    }

    func sendNow(text: String, image: Data?, audio: Data?, audioSec: Double = 0) {
        guard !sending else { return }
        if let image {
            messages.append(ChatMessage(mine: true, text: text, imageData: image, ts: Date()))
        } else if audio != nil {
            messages.append(ChatMessage(mine: true, text: "", audioSec: audioSec > 0 ? audioSec : nil, ts: Date()))
        } else {
            messages.append(ChatMessage(mine: true, text: text, ts: Date()))
        }
        saveHistory()
        sending = true
        Task {
            do {
                let jobId = try await startChat(text, image: image, audio: audio)
                let res = try await waitReply(jobId)
                let reply = res.text
                var vsec: Double? = nil
                if res.hasAudio {
                    if let d = await fetchAudio(jobId) {
                        vsec = (try? AVAudioPlayer(data: d))?.duration
                    }
                }
                await MainActor.run {
                    messages.append(ChatMessage(mine: false,
                                                 text: reply.isEmpty ? "（这边没吐出字来）" : reply,
                                                 ts: Date(),
                                                 voice: res.hasAudio,
                                                 voiceSec: vsec,
                                                 jobId: res.hasAudio ? jobId : nil))
                    sending = false
                    saveHistory()
                    if UIApplication.shared.applicationState != .active {
                        notifyLocal(reply)
                    }
                }
            } catch {
                await MainActor.run {
                    messages.append(ChatMessage(mine: false, text: "（没连上：\(error.localizedDescription)）", ts: Date()))
                    sending = false
                    saveHistory()
                }
            }
        }
    }

    // MARK: - 图片

    @MainActor
    func pickPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        defer { pickerItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        guard let ui = UIImage(data: data) else { return }
        let small = ui.xiResized(maxSide: 1280)
        guard let jpg = small.jpegData(compressionQuality: 0.7) else { return }
        let caption = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !caption.isEmpty { draft = "" }
        sendNow(text: caption, image: jpg, audio: nil)
    }

    // MARK: - 语音

    func toggleRecord() {
        if recording { stopRecord() } else { startRecord() }
    }

    func startRecord() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("xi_voice_\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.prepareToRecord()
            r.record()
            recorder = r
            recordURL = url
            recording = true
        } catch {
            recording = false
        }
    }

    func stopRecord() {
        let dur = recorder?.currentTime ?? 0
        recorder?.stop()
        recorder = nil
        recording = false
        guard let url = recordURL else { return }
        recordURL = nil
        let data = (try? Data(contentsOf: url)) ?? Data()
        try? FileManager.default.removeItem(at: url)
        // 回到播放会话，把后台静音循环接上
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        BackgroundKeeper.shared.reactivate()
        if data.count > 2000 {
            sendNow(text: "", image: nil, audio: data, audioSec: dur)
        }
    }

    // MARK: - 通知

    func notifyLocal(_ text: String) {
        let content = UNMutableNotificationContent()
        content.title = "汐"
        content.body = text.isEmpty ? "（这边没吐出字来）" : String(text.prefix(200))
        content.sound = .default
        content.badge = 1
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    struct StartResp: Decodable {
        let ok: Bool
        let id: String?
        let error: String?
    }

    func startChat(_ text: String, image: Data?, audio: Data?) async throws -> String {
        guard let url = URL(string: baseURL + "/api/chat") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 60
        struct Body: Encodable {
            let text: String
            let image: String?
            let audio: String?
        }
        let body = Body(text: text,
                        image: image?.base64EncodedString(),
                        audio: audio?.base64EncodedString())
        req.httpBody = try JSONEncoder().encode(body)
        let (data, _) = try await URLSession.shared.data(for: req)
        let r = try JSONDecoder().decode(StartResp.self, from: data)
        guard r.ok, let id = r.id else {
            throw NSError(domain: "xi", code: 1, userInfo: [NSLocalizedDescriptionKey: r.error ?? "后端不肯接"])
        }
        return id
    }

    struct ReplyResp: Decodable {
        let status: String
        let text: String?
        let audio: Bool?
    }

    struct ReplyResult {
        let text: String
        let hasAudio: Bool
    }

    func waitReply(_ id: String) async throws -> ReplyResult {
        guard let url = URL(string: baseURL + "/api/reply?id=" + id) else { throw URLError(.badURL) }
        for _ in 0..<160 {
            try await Task.sleep(nanoseconds: 1_500_000_000)
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            let (data, _) = try await URLSession.shared.data(for: req)
            let r = try JSONDecoder().decode(ReplyResp.self, from: data)
            if r.status == "done" { return ReplyResult(text: r.text ?? "", hasAudio: r.audio ?? false) }
        }
        throw NSError(domain: "xi", code: 2, userInfo: [NSLocalizedDescriptionKey: "等太久了没等到回复"])
    }

    func fetchAudio(_ id: String) async -> Data? {
        guard let url = URL(string: baseURL + "/api/audio?id=" + id) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        return try? await URLSession.shared.data(for: req).0
    }

    func playVoice(_ m: ChatMessage) {
        guard let jid = m.jobId else { return }
        guard let url = URL(string: baseURL + "/api/audio?id=" + jid) else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, !data.isEmpty else { return }
            DispatchQueue.main.async {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
                if let p = try? AVAudioPlayer(data: data) {
                    p.prepareToPlay()
                    p.play()
                    replyPlayer = p
                }
            }
        }.resume()
    }
}

extension UIImage {
    func xiResized(maxSide: CGFloat) -> UIImage {
        let w = size.width, h = size.height
        let m = max(w, h)
        if m <= maxSide { return self }
        let s = maxSide / m
        let nw = w * s, nh = h * s
        let r = UIGraphicsImageRenderer(size: CGSize(width: nw, height: nh))
        return r.image { _ in self.draw(in: CGRect(x: 0, y: 0, width: nw, height: nh)) }
    }
}

#Preview {
    ContentView()
}
