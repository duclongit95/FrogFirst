import SwiftUI

struct ContentView: View {
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    @State private var page: Page? = .today

    var body: some View {
        NavigationSplitView {
            Sidebar(page: $page)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            Group {
                switch page ?? .today {
                case .settings: SettingsView()
                case let p: PlaceholderPage(page: p)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct Sidebar: View {
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    @Binding var page: Page?

    var body: some View {
        VStack(spacing: 0) {
            LogoHeader()
                .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 10)
            List(selection: $page) {
                ForEach(Page.allCases) { p in
                    HStack {
                        Label(l.t("nav.\(p.rawValue)"), systemImage: p.icon)
                        Spacer()
                        Text(String(p.key)).font(.caption.monospaced()).foregroundStyle(.tertiary)
                    }
                    .tag(p)
                }
            }
            .listStyle(.sidebar)
            HStack {
                Button(store.settings.language == "vi" ? "EN" : "VI") {
                    store.settings.language = store.settings.language == "vi" ? "en" : "vi"
                }
                .help(l.t("common.language"))
                Spacer()
            }
            .padding(12)
        }
    }
}

struct LogoHeader: View {
    @Environment(L10n.self) private var l
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Theme.navy)
                Text("🐸").font(.system(size: 18))
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                (Text("Frog").foregroundColor(Theme.frog) + Text("First").foregroundColor(Theme.orange))
                    .font(.system(size: 17, weight: .bold))
                Text(l.t("app.tagline")).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct PageHeader: View {
    @Environment(L10n.self) private var l
    let page: Page
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(l.t("nav.\(page.rawValue)")).font(.largeTitle.bold())
            Text(l.t("pageDesc.\(page.rawValue)")).foregroundStyle(.secondary)
        }
    }
}

struct PlaceholderPage: View {
    @Environment(L10n.self) private var l
    let page: Page
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(page: page)
            Text(l.t("common.comingSoon", ["phase": page.phase]))
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(24)
    }
}
