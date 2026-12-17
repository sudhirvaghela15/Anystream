import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let featured = app.homeMovies.first {
                    featuredBanner(featured)
                }

                if app.isLoadingHome && app.homeMovies.isEmpty {
                    ProgressView("Loading trending titles…")
                        .frame(maxWidth: .infinity)
                        .padding(60)
                } else if let error = app.homeError, app.homeMovies.isEmpty {
                    LoadingErrorView(message: error) {
                        Task { await app.refreshHome() }
                    }
                } else {
                    if !app.homeMovies.isEmpty {
                        MediaRow(title: "Trending Movies", items: app.homeMovies)
                    }
                    if !app.homeTV.isEmpty {
                        MediaRow(title: "Trending Series", items: app.homeTV)
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .navigationTitle("AnyStream")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await app.refreshHome() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(app.isLoadingHome)
            }
        }
        .navigationDestination(for: MediaItem.self) { item in
            DetailView(item: item)
        }
        .task {
            if app.homeMovies.isEmpty {
                await app.refreshHome()
            }
        }
        .refreshable {
            await app.refreshHome()
        }
    }

    private func featuredBanner(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Trending now")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.white.opacity(0.7))
            Text(item.displayTitle)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            if let overview = item.overview, !overview.isEmpty {
                Text(overview)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
                    .frame(maxWidth: 620, alignment: .leading)
            }
            NavigationLink(value: item) {
                Label("View Details", systemImage: "info.circle")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 260, alignment: .bottomLeading)
        .background {
            ZStack {
                Color.secondary.opacity(0.15)
                if let url = TMDBClient.imageURL(item.backdropPath ?? item.posterPath, size: "w780") {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case let .success(image):
                            image.resizable().scaledToFill()
                        default:
                            Color.clear
                        }
                    }
                }
            }
        }
        .overlay {
            LinearGradient(
                colors: [.black.opacity(0.15), .black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }
}
