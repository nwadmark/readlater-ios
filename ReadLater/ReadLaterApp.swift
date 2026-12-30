import SwiftUI
#if os(iOS)
import GoogleSignIn
import SafariServices
#endif

@main
struct ReadLaterApp: App {
    var body: some Scene {
        WindowGroup {
            Root()
            #if os(iOS)
                .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
            #endif
        }
    }
}

enum Page: Equatable { case library, add, detail, account, edit, delete }

struct Root: View {
    #if os(iOS)
    @StateObject var model = LibraryStore()
    @Environment(\.scenePhase) private var phase
    @AppStorage("welcomed") private var welcomed = false
    @State var browser: Article?
    @Environment(\.dynamicTypeSize) private var typeSize
    #else
    @State var model = SampleStore()
    @State var welcomed = false
    #endif
    @State var page = Page.library
    @State var selected = ""
    @State var query = ""
    @State var filter = 0
    @State var address = ""
    @State var title = ""
    @State var validation = ""

    var body: some View {
        VStack(spacing: 0) {
            if !welcomed {
                welcome
            } else if page == .library {
                library
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Button(action: back) {
                            HStack {
                                Glyph("chevron.left", "‹")
                                Text(page == .edit || page == .delete ? "Details" : "Library")
                            }.frame(minHeight: 44)
                        }.foregroundStyle(azure)
                        if page == .account {
                            account
                        } else if page == .add || page == .edit {
                            editor
                        } else if let item = model.shelf.items.first(where: { $0.id == selected }) {
                            detail(item)
                        } else {
                            Text("This link is no longer in your library.")
                        }
                        feedback
                    }.padding(22).frame(maxWidth: 640)
                }
            }
        }
        .buttonStyle(.plain)
        .tint(azure)
        #if os(iOS)
        .task { model.activate() }
        .onChange(of: phase) { _, next in
            if next == .active { model.activate() }
        }
        .sheet(item: $browser) { item in
            if let url = validated(item.url) { Reader(url: url).ignoresSafeArea() }
        }
        #endif
    }

    func back() {
        validation = ""
        page = page == .edit || page == .delete ? .detail : .library
    }

    var welcome: some View {
        ScrollView {
            VStack(spacing: 18) {
                artwork.padding(.top, 54).padding(.bottom, 24)
                Text("ReadLater").font(.system(size: 46, weight: .light))
                Text("Curate your curiosity.").font(.title3).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 24) {
                    tip("square.and.arrow.up", "↑", "Save from anywhere", "Tap Share, then ReadLater in Safari or another app.")
                    tip("pin", "◇", "Pick what’s next", "Pin a few links to keep them at the top of your library.")
                }.padding(.vertical, 26)
                primary("Open my library") { welcomed = true }
                Text("Start on this device. Sign in anytime to sync.").font(.footnote).foregroundStyle(.secondary)
            }.padding(24).frame(maxWidth: 480)
        }
    }

    var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(azure.opacity(0.16))
                .frame(width: 102, height: 124).rotationEffect(.degrees(-16)).offset(x: -23, y: 2)
            RoundedRectangle(cornerRadius: 12).fill(azure)
                .frame(width: 101, height: 124).rotationEffect(.degrees(12)).offset(x: 19, y: 2)
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 11).fill(Color.white)
                    .frame(width: 100, height: 120).shadow(color: Color.black.opacity(0.14), radius: 10, y: 5)
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().fill(azure).frame(width: 32, height: 5)
                    Capsule().fill(Color.gray.opacity(0.35)).frame(width: 68, height: 4)
                    Capsule().fill(Color.gray.opacity(0.35)).frame(width: 68, height: 4)
                    Capsule().fill(Color.gray.opacity(0.35)).frame(width: 47, height: 4)
                }.padding(.top, 46).padding(.trailing, 16)
                Ribbon().fill(azure).frame(width: 17, height: 35).padding(.trailing, 16)
            }.rotationEffect(.degrees(-3))
        }.frame(height: 148).accessibilityHidden(true)
    }

    func tip(_ icon: String, _ fallback: String, _ heading: String, _ caption: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Glyph(icon, fallback).font(.title2).foregroundStyle(azure).frame(width: 32)
            VStack(alignment: .leading, spacing: 5) {
                Text(heading).font(.headline)
                Text(caption).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    var library: some View {
        let rows = model.shelf.filtered(query, filter)
        return VStack(spacing: 0) {
            HStack {
                Ribbon().fill(azure).frame(width: 17, height: 24)
                Text("ReadLater").font(.title2.weight(.light))
                Spacer()
                Button { model.toggleGrid() } label: {
                    Glyph(model.shelf.grid ? "list.bullet" : "square.grid.2x2", model.shelf.grid ? "☰" : "⊞")
                        .font(.title3).frame(width: 44, height: 44)
                }.accessibilityLabel(model.shelf.grid ? "List view" : "Grid view")
                Button { page = .account } label: {
                    Glyph("person.crop.circle", "◎").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Account and sync")
            }.padding(.top, 8)
            HStack {
                Glyph("magnifyingglass", "⌕").foregroundStyle(.secondary)
                TextField("Search titles and links", text: $query)
                if !query.isEmpty {
                    Button { query = "" } label: { Glyph("xmark.circle.fill", "×") }.accessibilityLabel("Clear search")
                }
            }.padding(.horizontal, 14).frame(minHeight: 46)
                .background(Color.gray.opacity(0.10)).clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.top, 10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 15) {
                    tab("All", 0)
                    tab("To Read", 1)
                    tab("In Progress", 2)
                    tab("Finished", 3)
                    tab("Pinned", 4)
                }
            }.padding(.top, 8)
            Divider()
            feedback
            ScrollView {
                if rows.isEmpty {
                    empty
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(rows) { item in
                            card(item)
                        }
                    }.padding(.vertical, 14)
                }
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await model.synchronize() }
            #endif
            HStack {
                Text("\(model.shelf.items.count) saved").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Button {
                    address = ""
                    title = ""
                    page = .add
                } label: {
                    HStack {
                        Glyph("plus", "+")
                        Text("Add link").font(.headline)
                    }.padding(.horizontal, 22).frame(minHeight: 50).foregroundStyle(Color.white)
                        .background(azure).clipShape(Capsule())
                }
            }.padding(.vertical, 10)
        }.padding(.horizontal, 18).frame(maxWidth: 760)
    }

    var compactGrid: Bool {
        #if os(iOS)
        return model.shelf.grid && !typeSize.isAccessibilitySize
        #else
        return model.shelf.grid
        #endif
    }

    var columns: [GridItem] {
        compactGrid ? [GridItem(.flexible()), GridItem(.flexible())] : [GridItem(.flexible())]
    }

    func tab(_ text: String, _ index: Int) -> some View {
        Button { filter = index } label: {
            VStack(spacing: 8) {
                Text(text).font(.subheadline.weight(.medium)).fixedSize(horizontal: true, vertical: false).foregroundStyle(filter == index ? azure : Color.secondary)
                Capsule().fill(filter == index ? azure : Color.clear).frame(height: 2)
            }.padding(.top, 12).frame(minHeight: 46)
        }
        #if os(iOS)
        .accessibilityAddTraits(filter == index ? .isSelected : [])
        #endif
    }

    var empty: some View {
        VStack(spacing: 12) {
            if !query.isEmpty {
                Text("No matches").font(.title2)
                Button("Clear search") { query = "" }.foregroundStyle(azure)
            } else if filter != 0 {
                Text(filter == 4 ? "No pinned links" : "Nothing here yet").font(.title2)
                Text(filter == 4 ? "Open a link and tap Pin to put it first." : "Change a link’s status from its details.")
                    .foregroundStyle(.secondary)
                Button("Show all") { filter = 0 }.foregroundStyle(azure)
            } else if model.busy {
                ProgressView()
            } else {
                artwork.padding(.bottom, 12)
                Text("Your reading list").font(.title2.weight(.medium))
                Text("Add a link below or choose ReadLater from the Share menu in Safari.")
                    .foregroundStyle(.secondary).frame(maxWidth: 290)
            }
        }.multilineTextAlignment(.center).padding(.top, 64).frame(maxWidth: .infinity)
    }

    func card(_ item: Article) -> some View {
        Button {
            selected = item.id
            page = .detail
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(item.host).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    if model.shelf.pins.contains(item.id) {
                        Glyph("pin.fill", "◆").font(.caption).foregroundStyle(azure).accessibilityLabel("Pinned")
                    }
                }
                Text(item.name).font(.system(compactGrid ? .headline : .title3, design: .serif).weight(.semibold))
                    .multilineTextAlignment(.leading).lineLimit(3)
                HStack(spacing: 6) {
                    Circle().fill(item.status.tint).frame(width: 7, height: 7)
                    Text(item.status.label).font(.caption.weight(.medium))
                    #if os(iOS)
                    if !compactGrid {
                        Spacer()
                        Text(Date(timeIntervalSince1970: item.createdAt), style: .date).font(.caption).foregroundStyle(.secondary)
                    }
                    #endif
                }
            }.padding(16).frame(maxWidth: .infinity, minHeight: compactGrid ? 158 : 112, alignment: .leading)
                .background(Color.gray.opacity(0.075)).clipShape(RoundedRectangle(cornerRadius: 16))
        }
        #if os(iOS)
        .contextMenu {
            Button("Open") { open(item) }
            Button(model.shelf.pins.contains(item.id) ? "Unpin" : "Pin") { model.pin(item.id) }
            ForEach(Stage.allCases, id: \.rawValue) { stage in
                Button(stage.label) { model.stage(item.id, stage) }
            }
            ShareLink(item: item.url)
        }
        #endif
    }
}

struct Ribbon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: rect.width, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.height * 0.74))
        p.addLine(to: CGPoint(x: 0, y: rect.height))
        p.closeSubpath()
        return p
    }
}

struct Glyph: View {
    var symbol: String
    var fallback: String
    init(_ symbol: String, _ fallback: String) {
        self.symbol = symbol
        self.fallback = fallback
    }
    var body: some View {
        #if os(iOS)
        Image(systemName: symbol)
        #else
        Text(fallback)
        #endif
    }
}
