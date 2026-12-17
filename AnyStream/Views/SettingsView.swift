import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore

    @State private var tokenDraft = ""
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var confirmReset = false

    private var movieSources: [PlayerSource] {
        PlayerSource.allCases.filter { $0 != .hianime }
    }

    private var animeSources: [PlayerSource] {
        PlayerSource.allCases.filter { !$0.moviesOnly }
    }

    var body: some View {
        Form {
            Section {
                SecureField("TMDB API Read Access Token", text: $tokenDraft)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif

                HStack {
                    Button("Save Token") {
                        Task { await saveToken() }
                    }
                    .disabled(isSaving || tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if isSaving {
                        ProgressView().controlSize(.small)
                    }

                    Spacer()

                    Link(
                        "Get a free key",
                        destination: URL(string: "https://www.themoviedb.org/settings/api")!
                    )
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusIsError ? .red : .secondary)
                }

                Text("The token is stored in the Keychain, never in plain preferences. TMDB's API is free for non-commercial use with attribution.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("TMDB")
            }

            Section {
                Picker("Movies & TV", selection: $settings.movieSource) {
                    ForEach(movieSources) { source in
                        Text(source.label).tag(source)
                    }
                }

                Picker("Anime", selection: $settings.animeSource) {
                    ForEach(animeSources) { source in
                        Text(source.label).tag(source)
                    }
                }

                Toggle("Prefer dubbed anime", isOn: $settings.animeDub)

                Text("Vidrift is the default for movies/series; HiAnime is the default for anime and plays through the native HLS player.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Playback")
            }

            Section {
                ForEach(PlayerSource.allCases) { source in
                    HStack(alignment: .top) {
                        Text(source.label)
                        Spacer()
                        Text(source.note ?? (source.isEmbed ? "Embed web player" : "Native player"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }

                Text("Source domains were verified on 2026-12-14. Embed hosts rotate domains often — if one shows a blank frame, switch source.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Sources")
            }

            Section {
                Button("Reset Watch Progress", role: .destructive) {
                    confirmReset = true
                }
                .confirmationDialog(
                    "Delete all saved playback positions?",
                    isPresented: $confirmReset,
                    titleVisibility: .visible
                ) {
                    Button("Delete Progress", role: .destructive) {
                        library.clearProgress()
                    }
                }
            } header: {
                Text("Data")
            }

            Section {
                Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    .font(.caption)

                Link("TMDB API Terms", destination: URL(string: "https://www.themoviedb.org/documentation/api/terms-of-use")!)
                    .font(.caption)

                Text("Metadata: TMDB and AniList. Video: third-party embed hosts and HLS CDNs. AnyStream hosts no content and runs no remote server. Local proxy traffic never leaves 127.0.0.1 and requires a per-session token.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("Personal use only. This app is not distributed through the App Store. Only stream content you have the right to watch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Version")
                    Spacer()
                    Text(version)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            } header: {
                Text("About")
            } footer: {
                Text("AnyStream Native — a SwiftUI port of a GPL-3.0 Electron app. Built for personal macOS/iOS sideloading.")
                    .font(.caption2)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .task {
            tokenDraft = settings.tmdbToken
        }
    }

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private func saveToken() async {
        let trimmed = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSaving = true
        statusMessage = nil
        statusIsError = false

        let client = TMDBClient(token: trimmed)
        do {
            _ = try await client.trending(kind: .movie)
            settings.tmdbToken = trimmed
            app.configure()
            await app.refreshHome()
            statusMessage = "Token verified and saved."
        } catch {
            statusIsError = true
            statusMessage = "Token check failed: \(error.localizedDescription)"
        }

        isSaving = false
    }
}
