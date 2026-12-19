import SwiftUI

struct ChatMessage: Identifiable {
    let id = UUID()
    let mine: Bool
    let text: String
}

struct ContentView: View {
    @AppStorage("server") private var server: String = "http://192.168.1.2:8787"
    @State private var messages: [ChatMessage] = [
        ChatMessage(mine: false, text: "在。")
    ]
    @State private var draft: String = ""
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(messages) { m in
                            HStack {
                                if m.mine { Spacer(minLength: 40) }
                                Text(m.text)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(m.mine ? Color.accentColor.opacity(0.25) : Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                if !m.mine { Spacer(minLength: 40) }
                            }
                        }
                    }
                    .padding()
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("跟汐说点什么…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                    Button("发") {
                        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        messages.append(ChatMessage(mine: true, text: t))
                        draft = ""
                        // v0.1：后端还没接上，先本地回一句
                        messages.append(ChatMessage(mine: false, text: "（还没接后端）"))
                    }
                    .buttonStyle(.borderedProminent)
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
        }
    }
}

#Preview {
    ContentView()
}
