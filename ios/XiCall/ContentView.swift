import SwiftUI
import UIKit
import UserNotifications

struct ChatMessage: Identifiable {
    let id = UUID()
    let mine: Bool
    let text: String
}

struct ContentView: View {
    @AppStorage("server") private var server: String = "http://192.168.31.20:8787"
    @State private var messages: [ChatMessage] = []
    @State private var draft: String = ""
    @State private var sending = false
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(messages) { m in
                                bubble(m).id(m.id)
                            }
                            if sending {
                                HStack {
                                    Text("汐在打字…")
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
                    TextField("跟汐说点什么…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                    Button("发") { send() }
                        .buttonStyle(.borderedProminent)
                        .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(10)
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
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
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
        HStack {
            if m.mine { Spacer(minLength: 40) }
            Text(m.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(m.mine ? Color.accentColor.opacity(0.25) : Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .textSelection(.enabled)
            if !m.mine { Spacer(minLength: 40) }
        }
    }

    var baseURL: String {
        server.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func send() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        messages.append(ChatMessage(mine: true, text: t))
        draft = ""
        sending = true
        Task {
            do {
                let jobId = try await startChat(t)
                let reply = try await waitReply(jobId)
                await MainActor.run {
                    messages.append(ChatMessage(mine: false, text: reply.isEmpty ? "（这边没吐出字来）" : reply))
                    sending = false
                    if UIApplication.shared.applicationState != .active {
                        notifyLocal(reply)
                    }
                }
            } catch {
                await MainActor.run {
                    messages.append(ChatMessage(mine: false, text: "（没连上：\(error.localizedDescription)）"))
                    sending = false
                }
            }
        }
    }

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

    func startChat(_ text: String) async throws -> String {
        guard let url = URL(string: baseURL + "/api/chat") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 30
        struct Body: Encodable { let text: String }
        req.httpBody = try JSONEncoder().encode(Body(text: text))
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
    }

    func waitReply(_ id: String) async throws -> String {
        guard let url = URL(string: baseURL + "/api/reply?id=" + id) else { throw URLError(.badURL) }
        for _ in 0..<160 {
            try await Task.sleep(nanoseconds: 1_500_000_000)
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            let (data, _) = try await URLSession.shared.data(for: req)
            let r = try JSONDecoder().decode(ReplyResp.self, from: data)
            if r.status == "done" { return r.text ?? "" }
        }
        throw NSError(domain: "xi", code: 2, userInfo: [NSLocalizedDescriptionKey: "等太久了没等到回复"])
    }
}

#Preview {
    ContentView()
}
