import SwiftData
import Core
import SwiftUI

struct MoviesListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Movie.addedAt, order: .reverse) private var movies: [Movie]
    @State private var showingAddMovie = false
    @Environment(\.moduleLayout) private var layout

    private var watchlist: [Movie] { movies.filter { !$0.isWatched } }
    private var watched: [Movie] { movies.filter(\.isWatched) }

    var body: some View {
        NavigationStack {
            Group {
                if movies.isEmpty, layout == .tabs {
                    CardPage {
                        EmptyStateCard("No movies yet", message: "Keep a watchlist and tick films off as you see them.", button: "Add a movie") { showingAddMovie = true }
                    }
                } else if movies.isEmpty {
                    ContentUnavailableView {
                        Label("No movies yet", systemImage: "film")
                    } description: {
                        Text("Keep a watchlist and tick films off as you see them.")
                    } actions: {
                        Button("Add Movie") { showingAddMovie = true }
                            .modulePrimaryAction()
                    }
                } else if layout == .sidebar {
                    MacMoviesGrid(watchlist: watchlist, watched: watched) { modelContext.delete($0) }
                } else {
                    ModuleList {
                        if !watchlist.isEmpty {
                            Section("Watchlist") {
                                ForEach(watchlist) { movie in
                                    movieLink(movie)
                                }
                                .onDelete { delete(watchlist, at: $0) }
                            }
                        }
                        if !watched.isEmpty {
                            Section("Watched") {
                                ForEach(watched) { movie in
                                    movieLink(movie)
                                }
                                .onDelete { delete(watched, at: $0) }
                            }
                        }
                    }
                    .phonePage()
                }
            }
            .navigationTitle("Movies")
            .moduleScreen()
            .toolbar {
                TVSettingsToolbarLink(layout: layout)
                BarItem {
                    Button {
                        showingAddMovie = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddMovie) {
                AddMovieView()
            }
        }
    }

    private func movieLink(_ movie: Movie) -> some View {
        NavigationLink {
            MovieDetailView(movie: movie)
        } label: {
            MovieRow(movie: movie)
        }
    }

    private func delete(_ source: [Movie], at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(source[index])
        }
    }
}

/// The circle still ticks a movie off in place; the rest of the row opens it.
private struct MovieRow: View {
    @Bindable var movie: Movie

    var body: some View {
        HStack(spacing: 14) {
            Button {
                movie.setWatched(!movie.isWatched)
            } label: {
                TickImage(isOn: movie.isWatched)
            }
            // Borderless, or the whole row's tap goes to this button and the
            // link never opens.
            .buttonStyle(.borderless)
            .accessibilityLabel(movie.isWatched ? "Mark \(movie.title) unwatched" : "Mark \(movie.title) watched")

            PosterView(path: movie.posterPath, width: 40)
            RowText(movie.title, detail: detail)
        }
    }

    private var detail: String {
        [movie.releaseDate?.formatted(.dateTime.year()), movie.formattedRuntime, movie.hasReleased() ? nil : "Unreleased"]
            .compactMap(\.self).joined(separator: " · ")
    }
}

/// A phone row's ring to tick, with room around it for a thumb.
struct TickImage: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.title2)
            .foregroundStyle(isOn ? Look.blue : Look.ring)
            .frame(minWidth: 32, minHeight: 44)
            .contentShape(.rect.inset(by: -6))
    }
}
