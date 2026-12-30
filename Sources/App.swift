import SwiftUI
import UniformTypeIdentifiers

let accent = Color(red: 0.71, green: 0.60, blue: 1.0)
func title(_ f: String) -> String { (f as NSString).deletingPathExtension }

@main struct MystifyApp: App {
    @StateObject private var player = Player()
    var body: some Scene {
        WindowGroup { Root().environmentObject(player).tint(accent).preferredColorScheme(.dark) }
    }
}

struct Root: View {
    @EnvironmentObject var p: Player
    @State private var importing = false
    @State private var showPlayer = false
    @State private var naming = false
    @State private var name = ""
    var body: some View {
        NavigationStack {
            List {
                Section("Playlist") {
                    ForEach(p.playlists.keys.sorted(), id: \.self) { n in
                        NavigationLink(n) {
                            List { Songs(list: p.playlists[n] ?? []) }.navigationTitle(n)
                        }
                        .swipeActions { Button("Elimina", role: .destructive) { p.playlists[n] = nil } }
                    }
                    Button("Nuova playlist") { name = ""; naming = true }
                }
                Section("Brani") {
                    if p.tracks.isEmpty { Text("Tocca Importa per aggiungere musica e file .lrc.") }
                    Songs(list: p.tracks)
                }
            }
            .navigationTitle("Mystify")
            .toolbar { Button("Importa") { importing = true } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) {
                if case .success(let u) = $0 { p.importFiles(u) }
            }
            .alert("Nuova playlist", isPresented: $naming) {
                TextField("Nome", text: $name)
                Button("Crea") { if !name.isEmpty && p.playlists[name] == nil { p.playlists[name] = [] } }
                Button("Annulla", role: .cancel) {}
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let c = p.current {
                HStack {
                    Button(title(c)) { showPlayer = true }.lineLimit(1).foregroundStyle(.white)
                    Spacer()
                    Button { p.toggle() } label: { Image(systemName: p.playing ? "pause.fill" : "play.fill") }
                }
                .padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal)
            }
        }
        .sheet(isPresented: $showPlayer) { NowPlaying() }
    }
}

struct Songs: View {
    @EnvironmentObject var p: Player
    let list: [String]
    var body: some View {
        ForEach(Array(list.enumerated()), id: \.offset) { i, t in
            Button(title(t)) { p.play(list, at: i) }
                .foregroundStyle(p.current == t ? accent : .white)
                .contextMenu {
                    Button("Aggiungi alla coda") { p.addToQueue(t) }
                    ForEach(p.playlists.keys.sorted(), id: \.self) { n in
                        Button("Aggiungi a \(n)") { p.playlists[n]?.append(t) }
                    }
                }
        }
    }
}

struct NowPlaying: View {
    @EnvironmentObject var p: Player
    @State private var tab = 0
    var active: Int? { p.lyrics.lastIndex { $0.at <= p.time } }
    var body: some View {
        VStack(spacing: 20) {
            Text(title(p.current ?? "")).font(.title2.bold()).lineLimit(2).padding(.top, 30)
            Picker("", selection: $tab) {
                Text("Testo").tag(0); Text("Coda").tag(1); Text("Equalizzatore").tag(2)
            }.pickerStyle(.segmented)
            if tab == 0 {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if p.lyrics.isEmpty { Text("Nessun testo: importa un .lrc con lo stesso nome del brano.") }
                            ForEach(p.lyrics.indices, id: \.self) { i in
                                Text(p.lyrics[i].text).font(.title3.bold()).id(i)
                                    .opacity(i == active ? 1 : 0.35)
                                    .onTapGesture { p.seek(p.lyrics[i].at) }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: active) { _, i in if let i { withAnimation { proxy.scrollTo(i, anchor: .center) } } }
                }
            } else if tab == 1 {
                List(Array(p.queue.enumerated()), id: \.offset) { i, t in
                    Button(title(t)) { p.play(p.queue, at: i) }.foregroundStyle(i == p.index ? accent : .white)
                }.listStyle(.plain)
            } else {
                ForEach(Array(["60", "150", "400", "1k", "2.4k", "15k"].enumerated()), id: \.offset) { i, f in
                    HStack { Text(f).frame(width: 45); Slider(value: $p.gains[i], in: -12...12) }
                }
                Spacer()
            }
            Slider(value: Binding(get: { p.time }, set: { p.seek($0) }), in: 0...max(p.duration, 1))
            HStack(spacing: 44) {
                Button { p.shuffle() } label: { Image(systemName: "shuffle") }
                Button { p.previous() } label: { Image(systemName: "backward.fill") }
                Button { p.toggle() } label: { Image(systemName: p.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 64)) }
                Button { p.next() } label: { Image(systemName: "forward.fill") }
            }.font(.title2)
        }
        .padding()
        .background(LinearGradient(colors: [accent.opacity(0.35), .black], startPoint: .top, endPoint: .center))
    }
}
