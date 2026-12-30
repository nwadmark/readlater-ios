#if os(iOS)
import SwiftUI
import LinkPresentation
import GoogleSignIn
import Network

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var shelf = Shelf()
    @Published private(set) var account: String?
    @Published private(set) var busy = false
    @Published var message = ""
    private var scope = "guest"
    private var loaded = false
    private var revision = 0
    private var fetching = Set<String>()
    private var attempted = Set<String>()
    private var syncing = false
    private let monitor = NWPathMonitor()
    var configured: Bool { Sync.endpoint != nil && Sync.client != nil }
    var guestCount: Int { (try? read("guest").items.count) ?? 0 }

    init() {
        let defaults = UserDefaults.standard
        if let previous = defaults.string(forKey: "scope"), let email = defaults.string(forKey: "account") {
            scope = previous
            account = email
        }
        monitor.pathUpdateHandler = { [weak self] path in
            if path.status == .satisfied {
                Task { @MainActor in
                    self?.attempted.removeAll()
                    self?.activate()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "ReadLater.reachability"))
    }

    private func file(_ key: String) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return root.appendingPathComponent("shelf-" + key + ".json")
    }

    private func read(_ key: String) throws -> Shelf {
        let url = try file(key)
        guard FileManager.default.fileExists(atPath: url.path) else { return Shelf() }
        return try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: url))
    }

    @discardableResult
    private func commit(_ next: Shelf) -> Bool {
        guard loaded else { message = "Can’t open the library. Reopen the app to retry."; return false }
        do {
            try JSONEncoder().encode(next).write(to: file(scope), options: [.atomic, .completeFileProtection])
            revision += 1
            shelf = next
            return true
        } catch {
            message = "Couldn’t save changes. Check device storage."
            return false
        }
    }

    private func switchTo(_ key: String, email: String?) throws {
        let next = try read(key)
        try Inbox.select(key)
        UserDefaults.standard.set(email, forKey: "account")
        UserDefaults.standard.set(email == nil ? nil : key, forKey: "scope")
        account = email
        scope = key
        shelf = next
        loaded = true
        revision += 1
        attempted.removeAll()
        message = ""
    }

    func activate() {
        do {
            if !loaded { try switchTo(scope, email: account) }
            if let folder = Inbox.folder {
                let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                for file in files where file.pathExtension == "capture" {
                    let capture = try JSONDecoder().decode(Capture.self, from: Data(contentsOf: file))
                    guard capture.scope == scope else { continue }
                    if shelf.items.contains(where: { $0.url == capture.url }) {
                        message = "This link is already saved."
                    } else if let error = save(capture.url, "", editing: nil, date: capture.date) {
                        message = error
                        continue
                    }
                    try FileManager.default.removeItem(at: file)
                }
            }
        } catch { message = "Couldn’t load saved links. Reopen the app to retry." }
        fetchTitles()
        schedule()
    }

    func save(_ input: String, _ title: String, editing: String?, date: Date = Date()) -> String? {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf16.count <= 1000, !text.contains("\0") else { return "Use a shorter title." }
        let label = text.isEmpty ? nil : text
        var next = shelf
        if let id = editing {
            guard let i = next.items.firstIndex(where: { $0.id == id }) else { return "Link no longer available." }
            next.items[i].title = label
            if account != nil { next.queue.append(Change(action: "title", id: id, title: label)) }
        } else {
            guard let url = validated(input)?.absoluteString else { return "Enter a valid HTTP or HTTPS address." }
            guard !next.items.contains(where: { $0.url == url }) else { return "Already saved in your library." }
            let article = Article(id: UUID().uuidString, url: url, title: label, createdAt: date.timeIntervalSince1970)
            next.items.append(article)
            next.items.sort { $0.createdAt > $1.createdAt }
            if account != nil { next.queue.append(.create(article)) }
        }
        guard commit(next) else { return "Couldn’t save this link." }
        fetchTitles()
        schedule()
        return nil
    }

    func copyGuest() {
        guard account != nil, let guest = try? read("guest") else { return }
        var next = shelf
        for var item in guest.items where !next.items.contains(where: { $0.url == item.url }) {
            item.id = UUID().uuidString
            next.items.append(item)
            next.queue.append(.create(item))
            if item.status != .saved { next.queue.append(Change(action: "status", id: item.id, status: item.status)) }
        }
        next.items.sort { $0.createdAt > $1.createdAt }
        if commit(next) { message = "Copied new links. Originals remain on this device."; schedule() }
    }

    func toggleGrid() {
        var next = shelf
        next.grid.toggle()
        commit(next)
    }

    func pin(_ id: String) {
        var next = shelf
        next.pin(id)
        commit(next)
    }

    func stage(_ id: String, _ status: Stage) {
        var next = shelf
        guard let i = next.items.firstIndex(where: { $0.id == id }) else { return }
        next.items[i].status = status
        if account != nil { next.queue.append(Change(action: "status", id: id, status: status)) }
        if commit(next) { schedule() }
    }

    func remove(_ id: String) -> Bool {
        var next = shelf
        next.items.removeAll { $0.id == id }
        next.pins.removeAll { $0 == id }
        if account != nil { next.queue.append(Change(action: "delete", id: id)) }
        guard commit(next) else { return false }
        schedule()
        return true
    }

    private func fetchTitles() {
        // Limit concurrency and never block capture on a network call.
        for item in shelf.items where item.title == nil && fetching.count < 3 {
            guard !attempted.contains(item.id), !fetching.contains(item.id),
                  let url = validated(item.url) else { continue }
            fetching.insert(item.id)
            attempted.insert(item.id)
            let key = scope
            Task {
                defer { fetching.remove(item.id); fetchTitles() }
                let provider = LPMetadataProvider()
                provider.timeout = 8
                provider.shouldFetchSubresources = false
                guard let meta = try? await provider.startFetchingMetadata(for: url),
                      let title = meta.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !title.isEmpty, title.utf16.count <= 1000, !title.contains("\0"), key == scope,
                      let i = shelf.items.firstIndex(where: { $0.id == item.id && $0.title == nil }) else { return }
                var next = shelf
                next.items[i].title = title
                if account != nil { next.queue.append(Change(action: "metadata", id: item.id, title: title)) }
                if commit(next) { schedule() }
            }
        }
    }

    func login() {
        guard !busy, let client = Sync.client,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let presenter = scene.keyWindow?.rootViewController else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let google = GIDSignIn.sharedInstance
                google.configuration = GIDConfiguration(clientID: client)
                let result = try await google.signIn(withPresenting: presenter)
                guard let id = result.user.userID, !id.isEmpty, id.allSatisfy(\.isNumber),
                      let email = result.user.profile?.email else { throw SyncIssue.login }
                let token = try await Sync.token(for: id)
                _ = try await Sync.request(token)
                try switchTo(id, email: email)
                activate()
            } catch SyncIssue.invalid(let reason) { message = reason }
            catch { message = "Sign-in didn’t finish. Your device library is still here." }
        }
    }

    func signOut() {
        guard !busy else { message = "Wait for sync to finish, then sign out."; return }
        do {
            try switchTo("guest", email: nil)
            GIDSignIn.sharedInstance.signOut()
            activate()
        } catch { message = "Couldn’t open your device library." }
    }

    private func schedule() {
        guard account != nil, loaded else { return }
        Task { await synchronize() }
    }

    func synchronize() async {
        guard !syncing, !busy, account != nil, loaded else { return }
        syncing = true
        busy = true
        defer { syncing = false; busy = false }
        do {
            let token = try await Sync.token(for: scope)
            var duplicate = false
            while true {
                while let change = shelf.queue.first {
                    let result = try await Sync.request(token, change)
                    var next = shelf
                    next.queue.removeFirst()
                    if result.duplicate == true {
                        duplicate = true
                        next.queue.removeAll { $0.id == change.id }
                    }
                    guard commit(next) else { return }
                }
                let snapshot = revision
                let result = try await Sync.request(token)
                guard snapshot == revision else { continue }
                guard let items = result.items else { throw SyncIssue.unavailable }
                var next = shelf
                next.items = items
                let ids = Set(items.map(\.id))
                next.pins.removeAll { !ids.contains($0) }
                guard commit(next) else { return }
                if duplicate { message = "Already saved online. Kept the existing copy." }
                else if message.hasPrefix("Sync paused") { message = "" }
                return
            }
        } catch SyncIssue.login {
            message = "Sync paused. Sign out and sign back in to reconnect."
        } catch SyncIssue.invalid(let description) {
            message = "Sync paused. " + description
        } catch {
            message = "Sync paused. Changes are safe on this device."
        }
    }
}
#endif
