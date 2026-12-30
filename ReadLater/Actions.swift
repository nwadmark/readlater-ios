import SwiftUI
#if os(iOS)
import SafariServices

struct Reader: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = true
        return SFSafariViewController(url: url, configuration: configuration)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
#endif

extension Root {
    func primary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.headline).foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 54).background(azure).clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    var editor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(page == .edit ? "Edit title" : "Add a link").font(.largeTitle.weight(.light))
            if page == .add {
                TextField("Paste or type a URL", text: $address)
                    #if os(iOS)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    #endif
                    .padding().background(Color.gray.opacity(0.10)).clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text(address).font(.subheadline).foregroundStyle(.secondary)
            }
            TextField("Title (optional)", text: $title).padding().background(Color.gray.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            if page == .add {
                Text("Leave the title blank to fetch it automatically.").font(.footnote).foregroundStyle(.secondary)
            }
            if !validation.isEmpty { Text(validation).foregroundStyle(Color.red) }
            primary(page == .edit ? "Save changes" : "Save link") {
                if let error = model.save(address, title, editing: page == .edit ? selected : nil) {
                    validation = error
                } else {
                    if page == .add { filter = 0; query = "" }
                    back()
                }
            }
        }
    }

    func open(_ item: Article) {
        #if os(iOS)
        guard validated(item.url) != nil else { model.message = "This address can’t be opened."; return }
        browser = item
        #else
        model.message = "Reader opens on iPhone."
        #endif
        if item.status == .saved { model.stage(item.id, .reading) }
    }

    func detail(_ item: Article) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(item.host).font(.subheadline).foregroundStyle(azure)
            Text(item.name).font(.system(.largeTitle, design: .serif).weight(.medium))
            if page == .delete {
                Text("Delete this link from your library?")
                Button("Delete link") {
                    if model.remove(item.id) { page = .library }
                }.foregroundStyle(Color.red).frame(minHeight: 44)
                Button("Cancel") { back() }.frame(minHeight: 44)
            } else {
                if let summary = item.synopsis { Text(summary).foregroundStyle(.secondary) }
                primary("Open article") { open(item) }
                HStack {
                    Button(model.shelf.pins.contains(item.id) ? "Unpin" : "Pin") { model.pin(item.id) }
                    Spacer()
                    Button("Edit title") { address = item.url; title = item.title ?? ""; page = .edit }
                    #if os(iOS)
                    Spacer()
                    if let url = validated(item.url) { ShareLink(item: url) }
                    #endif
                }.frame(minHeight: 44).foregroundStyle(azure)
                Divider()
                Text("Reading status").font(.headline)
                ForEach(Stage.allCases, id: \.rawValue) { stage in
                    Button { model.stage(item.id, stage) } label: {
                        HStack {
                            Circle().fill(stage.tint).frame(width: 10, height: 10)
                            Text(stage.label)
                            Spacer()
                            if item.status == stage { Glyph("checkmark", "✓").foregroundStyle(azure) }
                        }.frame(minHeight: 44)
                    }
                }
                Divider()
                Text(item.url).font(.footnote).foregroundStyle(.secondary)
                Button("Delete link") { page = .delete }.foregroundStyle(Color.red).frame(minHeight: 44)
            }
        }
    }

    var account: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Your library").font(.largeTitle.weight(.light))
            #if os(iOS)
            if let account = model.account {
                Text(account).font(.headline)
                Text("Pull down in your library to sync. Pins stay on this device.")
                Button("Sync now") { model.activate() }.foregroundStyle(azure)
                if model.guestCount > 0 {
                    Button("Copy \(model.guestCount) device links to account") { model.copyGuest() }.foregroundStyle(azure)
                }
                Button("Sign out") { model.signOut() }.foregroundStyle(Color.red)
            } else {
                Text("Links stay on this device. Sign in to see your web library, then choose whether to copy your device links.")
                if model.configured {
                    primary("Sign in with Google") { model.login() }
                } else {
                    Text("Sync isn’t set up in this build.").foregroundStyle(.secondary)
                }
            }
            #else
            Text("This preview uses a temporary library. Google sync and Share are available in the configured iPhone app.")
            #endif
            Divider()
            tip("square.and.arrow.up", "↑", "Save from Safari", "Tap Share, scroll to More, then add ReadLater to Favorites.")
            tip("book", "≡", "Keep your place", "Opening a saved link moves it to In Progress. Mark it Finished when you’re done.")
        }
    }

    @ViewBuilder var feedback: some View {
        if model.busy { ProgressView().padding(8) }
        if !model.message.isEmpty {
            HStack {
                Text(model.message).font(.footnote)
                Spacer()
                #if os(iOS)
                if model.account != nil { Button("Retry") { model.activate() }.foregroundStyle(azure) }
                #endif
                Button { model.message = "" } label: { Glyph("xmark", "×").frame(width: 44, height: 44) }
                    .accessibilityLabel("Dismiss")
            }
        }
    }
}

#if !os(iOS)
struct SampleStore {
    var busy = false
    var message = ""
    var counter = 3
    var shelf = Shelf(items: [
        Article(id: "1", url: "https://www.apple.com/design/", title: "Design at Apple", status: .reading),
        Article(id: "2", url: "https://www.nasa.gov/missions/webb/", title: "A new view of the universe"),
        Article(id: "3", url: "https://www.swift.org/", title: "Explore the Swift language", status: .finished)
    ])
    mutating func toggleGrid() { shelf.grid.toggle() }
    mutating func pin(_ id: String) { shelf.pin(id) }
    mutating func remove(_ id: String) -> Bool { shelf.items.removeAll { $0.id == id }; return true }
    mutating func stage(_ id: String, _ stage: Stage) {
        if let i = shelf.items.firstIndex(where: { $0.id == id }) { shelf.items[i].status = stage }
    }
    mutating func save(_ address: String, _ title: String, editing: String?) -> String? {
        if let i = shelf.items.firstIndex(where: { $0.id == editing }) {
            shelf.items[i].title = title.isEmpty ? nil : title
        } else {
            guard address.contains("."), !address.contains(" ") else { return "Enter a web address." }
            let url = address.contains("://") ? address : "https://" + address
            guard !shelf.items.contains(where: { $0.url == url }) else { return "Already saved." }
            counter += 1
            shelf.items.insert(Article(id: String(counter), url: url, title: title.isEmpty ? nil : title), at: 0)
        }
        return nil
    }
}
#endif
