import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var settings: AppSettings

    @State private var token = ""
    @State private var isChecking = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header

                VStack(alignment: .leading, spacing: 18) {
                    Text("One-time setup")
                        .font(.title3.weight(.semibold))

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Create a free TMDB account", systemImage: "1.circle")
                        Label("Open Settings → API and copy the API Read Access Token", systemImage: "2.circle")
                        Label("Paste it below — it is stored in the Keychain", systemImage: "3.circle")
                    }
                    .font(.callout)

                    SecureField("TMDB API Read Access Token", text: $token)
                        .textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    HStack {
                        Button {
                            Task { await validate() }
                        } label: {
                            if isChecking {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Continue")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isChecking || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Link(
                            "Get a free API key",
                            destination: URL(string: "https://www.themoviedb.org/settings/api")!
                        )
                        .font(.callout)
                    }
                }
                .padding(22)
                .frame(maxWidth: 540)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 10) {
                    Label("Personal use only", systemImage: "lock.shield")
                        .font(.headline)
                    Text(
                        "AnyStream is not distributed on the App Store. It is a local client that " +
                        "opens third-party embed players and HLS streams. It hosts no video, runs no " +
                        "server and collects no analytics. Metadata comes from TMDB and AniList."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 540, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            #if os(iOS)
            .padding(.horizontal, 20)
            .padding(.vertical, 32)
            #else
            .padding(32)
            #endif
        }
        .task {
            token = settings.tmdbToken
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image("LogoMark")
                .resizable()
                .scaledToFit()
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
            Text("AnyStream")
                .font(.system(size: 34, weight: .bold, design: .rounded))
            Text("Native player for macOS and iOS")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func validate() async {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isChecking = true
        errorMessage = nil

        let client = TMDBClient(token: trimmed)
        do {
            _ = try await client.trending(kind: .movie)
            settings.tmdbToken = trimmed
            app.configure()
            await app.refreshHome()
        } catch {
            errorMessage = "TMDB rejected this token: \(error.localizedDescription)"
        }

        isChecking = false
    }
}
