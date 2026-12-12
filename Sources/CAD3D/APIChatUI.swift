import SwiftUI
#if APPSTORE || os(iOS)

struct ChatPanel: View {
    @ObservedObject var chat = ChatModel.shared; @State private var text = ""; @State private var showLogin = false
    var body: some View { content
#if os(macOS)
        .frame(width: 340).background(Color(nsColor: .windowBackgroundColor))
#endif
    }
    var content: some View { VStack(spacing: 0) {
        ScrollViewReader { sp in ScrollView { LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(chat.msgs) { m in bubble(m).id(m.id) } }.padding(10) }
            .onChange(of: chat.msgs.count) { _, _ in if let l = chat.msgs.last { withAnimation { sp.scrollTo(l.id, anchor: .bottom) } } } }
        Divider()
        HStack { TextField(T("Zpráva pro Claude…", "Message to Claude…"), text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder).onSubmit(send)
            if chat.busy { ProgressView() } else { Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title) }.disabled(text.isEmpty) } }.padding(8)
    }
    .sheet(isPresented: $showLogin) { NavigationStack { LoginView(done: { showLogin = false }).navigationTitle("Login") }.presentationDetents([.medium, .large]) } }
    func send() { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }; text = ""
        if t == "/login" { showLogin = true; return }
        if t == "/logout" { KeyStore.key = nil; chat.msgs.append(.init(role: "info", text: T("Odhlášeno.", "Logged out."))); return }
        if KeyStore.key?.isEmpty ?? true { showLogin = true; chat.msgs.append(.init(role: "info", text: T("Nejdřív se přihlas.", "Please log in first."))); return }
        chat.send(t) }
    @ViewBuilder func bubble(_ m: ChatModel.Msg) -> some View {
        switch m.role {
        case "user": HStack { Spacer(minLength: 40); Text(m.text).padding(10).background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: 12)) }
        case "assistant": HStack { Text(m.text).padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 12)); Spacer(minLength: 40) }
        default: Text(m.text).font(.caption).foregroundStyle(.secondary) } }
}


/// Menu přihlášení ve stylu `claude` /login
struct LoginView: View {
    var done: () -> Void
    @Environment(\.openURL) var openURL
    @State private var step = 0; @State private var key = ""; @State private var sel = 1; @State private var note: String?
    @State private var loggedIn = KeyStore.key?.isEmpty == false
    let items = [("Claude account with subscription", "Individual, Team, or Enterprise"), ("Anthropic Console account", "API usage billing"), ("3rd-party platform", "Bedrock, Microsoft Foundry, Google Vertex AI")]
    var body: some View { Group { if step == 1 { consoleStep } else { menu } }.font(.system(.body, design: .monospaced)) }

    var menu: some View { ScrollView { VStack(alignment: .leading, spacing: 14) {
        Text("Login").bold()
        Text("Claude Code can be used with your Claude subscription or billed based on API usage through your Console account.").foregroundStyle(.secondary)
        Text("Select login method:")
        VStack(alignment: .leading, spacing: 10) { ForEach(0..<3, id: \.self) { i in
            Button { sel = i + 1; choose(i + 1) } label: { HStack(alignment: .top, spacing: 6) {
                Text(sel == i + 1 ? "❯" : " ").foregroundStyle(.orange)
                (Text("\(i + 1). \(items[i].0)").foregroundColor(sel == i + 1 ? .orange : .primary) + Text(" · \(items[i].1)").foregroundColor(.secondary)).multilineTextAlignment(.leading) } }.buttonStyle(.plain) } }
        if let n = note { Text(n).font(.system(.callout, design: .monospaced)).foregroundStyle(.red) }
        if loggedIn { Button(role: .destructive) { KeyStore.key = nil; loggedIn = false; note = nil } label: { Text("/logout") }.padding(.top, 8) }
        Text("tap to select").foregroundStyle(.secondary).font(.caption)
    }.padding() } }

    func choose(_ n: Int) { switch n {
        case 1: note = T("Přihlášení předplatným (Claude account) je povolené jen v Claude Code, ne v cizích appkách. Použij volbu 2.", "Subscription login is only allowed in Claude Code, not in third-party apps. Use option 2.")
        case 2: note = nil; step = 1
        default: note = T("Bedrock / Foundry / Vertex AI zatím appka nepodporuje. Použij volbu 2.", "Bedrock / Foundry / Vertex AI are not supported by the app yet. Use option 2.") } }

    var consoleStep: some View { ScrollView { VStack(alignment: .leading, spacing: 14) {
        Text("Anthropic Console account").bold(); Text("API usage billing").foregroundStyle(.secondary)
        Button { openURL(URL(string: "https://console.anthropic.com/settings/keys")!) } label: { Label("1. Open the API keys page", systemImage: "safari") }
        SecureField("2. sk-ant-…", text: $key).textFieldStyle(.roundedBorder).autocorrectionDisabled()
        Button { KeyStore.key = key.trimmingCharacters(in: .whitespacesAndNewlines); ChatModel.shared.msgs.append(.init(role: "info", text: T("Přihlášeno přes Anthropic Console.", "Logged in via Anthropic Console."))); loggedIn = true; done(); step = 0 } label: { Label("3. Log in", systemImage: "checkmark.circle") }.disabled(key.count < 20)
        Button { step = 0 } label: { Text("‹ esc").foregroundStyle(.secondary) }
        Text(T("Klíč se ukládá jen do Keychainu zařízení a posílá se pouze na api.anthropic.com.", "The key is stored only in this device's Keychain and sent only to api.anthropic.com.")).font(.caption).foregroundStyle(.secondary)
    }.padding() } }
}

#endif
