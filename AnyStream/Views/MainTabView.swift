import SwiftUI

struct MainTabView: View {
    private enum Tab: Hashable, CaseIterable {
        case home
        case search
        case library
        case settings

        var title: String {
            switch self {
            case .home: return "Home"
            case .search: return "Search"
            case .library: return "Library"
            case .settings: return "Settings"
            }
        }
    }

    @EnvironmentObject private var app: AppState
    @State private var selection: Tab = .home

    #if os(macOS)
    // On macOS the player is pushed onto the active tab's NavigationStack, so
    // TabView would keep drawing its picker in the window toolbar over the
    // player. Own the stacks and the picker instead, so the tabs can be hidden
    // while the player is on screen. The paths live here so each tab still
    // returns to the page it was on when switching back.
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var libraryPath = NavigationPath()

    var body: some View {
        Group {
            switch selection {
            case .home:
                NavigationStack(path: $homePath) { HomeView() }
            case .search:
                NavigationStack(path: $searchPath) { SearchView() }
            case .library:
                NavigationStack(path: $libraryPath) { LibraryView() }
            case .settings:
                NavigationStack { SettingsView() }
            }
        }
        .toolbar {
            if !app.isPlayerActive {
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: $selection) {
                        ForEach(Tab.allCases, id: \.self) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 300)
                }
            }
        }
    }
    #else
    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                HomeView()
            }
            .tag(Tab.home)
            .tabItem { Label("Home", systemImage: "house.fill") }

            NavigationStack {
                SearchView()
            }
            .tag(Tab.search)
            .tabItem { Label("Search", systemImage: "magnifyingglass") }

            NavigationStack {
                LibraryView()
            }
            .tag(Tab.library)
            .tabItem { Label("Library", systemImage: "books.vertical.fill") }

            NavigationStack {
                SettingsView()
            }
            .tag(Tab.settings)
            .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
    }
    #endif
}
