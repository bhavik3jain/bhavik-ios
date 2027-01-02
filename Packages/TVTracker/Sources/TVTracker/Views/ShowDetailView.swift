import Core // Only reached on macOS, where Core stands in for the iOS-only SwiftUI API below.
import SwiftData
import SwiftUI

struct ShowDetailView: View {
    @Bindable var show: Show
    @Environment(\.modelContext) private var modelContext
    @Environment(\.moduleLayout) private var layout
    @State private var showingAddEpisode = false
    /// Seasons opened or closed by hand on this visit. Unset, a season is
    /// open until every aired episode is watched, then closed: a show many
    /// seasons in was a long scroll past seasons long finished.
    @State private var expansion: [Int: Bool] = [:]

    private var seasons: [(season: Int, episodes: [Episode])] {
        Dictionary(grouping: show.orderedEpisodes, by: \.seasonNumber)
            .map { (season: $0.key, episodes: $0.value.sorted { $0.episodeNumber < $1.episodeNumber }) }
            .sorted { $0.season < $1.season }
    }

    var body: some View {
        ModuleList {
            if layout == .tabs { phoneHeader } else { header }

            ForEach(seasons, id: \.season) { season, episodes in
                let expanded = isExpanded(season)
                Section(isExpanded: expanded) {
                    ForEach(episodes) { episode in
                        EpisodeRow(episode: episode)
                    }
                } header: {
                    SeasonHeader(show: show, season: season, episodes: episodes, isExpanded: expanded) { watched in
                        // Marking a season watched folds it away; unmarking
                        // opens it again.
                        expansion[season] = !watched
                    }
                }
            }

            Section {
                Button {
                    showingAddEpisode = true
                } label: {
                    Label("Add Episode", systemImage: "plus")
                }
            } footer: {
                if show.episodeCount == 0 {
                    Text("Add episodes by hand, or search TMDB when adding a show to pull the full episode list.")
                }
            }
        }
        .phonePage()
        .navigationTitle(show.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAddEpisode) {
            AddEpisodeView(show: show)
        }
        .episodeAlertBell(for: show)
    }

    @ViewBuilder
    private var header: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                PosterView(path: show.posterPath, width: 76)

                VStack(alignment: .leading, spacing: 8) {
                    if show.episodeCount > 0 {
                        HStack {
                            Text("\(show.watchedCount) of \(show.episodeCount) watched")
                                .font(.subheadline)
                            Spacer()
                            Text(show.progress, format: .percent.precision(.fractionLength(0)))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        ProgressView(value: show.progress)
                            .moduleTint()
                    }

                    if !show.overview.isEmpty {
                        Text(show.overview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                }
            }
            .padding(.vertical, 4)

            Picker("Status", selection: $show.statusRaw) {
                ForEach(ShowStatus.allCases, id: \.rawValue) { status in
                    Text(status.displayName).tag(status.rawValue)
                }
            }
        }

        if let next = show.nextUnwatched, next.hasAired() {
            Section {
                Button {
                    show.setWatched(next, true)
                    show.refreshStatus()
                } label: {
                    Label("Mark \(next.code) watched", systemImage: "checkmark.circle")
                }
                .moduleTint()
            }
        }
    }

    /// The phone's: the next episode and its tick on the navy card, then where
    /// the show stands and what it's about.
    @ViewBuilder
    private var phoneHeader: some View {
        Section {
            ShowLeadCard(show: show)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
        Section {
            Picker("Status", selection: $show.statusRaw) {
                ForEach(ShowStatus.allCases, id: \.rawValue) { status in
                    Text(status.displayName).tag(status.rawValue)
                }
            }
            if !show.overview.isEmpty {
                Text(show.overview)
                    .lookFont(15, relativeTo: .subheadline)
                    .foregroundStyle(Look.secondary)
            }
        }
    }

    private func isExpanded(_ season: Int) -> Binding<Bool> {
        Binding(
            get: { expansion[season] ?? !show.isSeasonWatched(season) },
            set: { expansion[season] = $0 }
        )
    }
}

private struct ShowLeadCard: View {
    let show: Show

    private var ready: Episode? { show.nextUnwatched.flatMap { $0.hasAired() ? $0 : nil } }

    var body: some View {
        let count = show.episodeCount == 0 ? "No episodes yet" : "\(show.watchedCount) of \(show.episodeCount) watched"
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                PosterView(path: show.posterPath, width: 76)
                VStack(alignment: .leading, spacing: 4) {
                    if let ready {
                        Text("Next, \(ready.code)")
                            .lookFont(15, relativeTo: .subheadline)
                            .foregroundStyle(Look.Tone.navy.secondary)
                    }
                    Text(ready.map { $0.name.isEmpty ? "Episode \($0.episodeNumber)" : $0.name } ?? count)
                        .lookFont(22, .semibold, tracking: -0.4, relativeTo: .title2)
                        .foregroundStyle(Look.Tone.navy.ink)
                    if ready != nil {
                        Text(count)
                            .lookFont(15, relativeTo: .subheadline)
                            .foregroundStyle(Look.Tone.navy.secondary)
                            .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            if show.episodeCount > 0 { LookBar(show.progress) }
            if let ready {
                SoftButton("Mark \(ready.code) watched", fills: true) {
                    show.setWatched(ready, true)
                    show.refreshStatus()
                }
            }
        }
        .padding(20)
        .navyCard()
    }
}

/// "Season 2", how far through it you are, and one button for the lot:
/// ticking a season episode by episode was the only way.
private struct SeasonHeader: View {
    let show: Show
    let season: Int
    let episodes: [Episode]
    @Binding var isExpanded: Bool
    /// Called with the season's new watched state after the button marks it.
    let didMark: (Bool) -> Void
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        let watched = episodes.count(where: \.isWatched)
        let isWatched = show.isSeasonWatched(season)
        let hasAired = episodes.contains { $0.hasAired() }
        HStack {
            // The chevron and title fold the season. Built here rather than
            // left to the list: only the sidebar list style draws a disclosure
            // control for a collapsible section, and the show's list isn't one.
            Button {
                withAnimation { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Text("Season \(season)")
                }
                .frame(minHeight: layout == .tabs ? 44 : nil)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(LayoutColor(phone: Look.ink, mac: .secondary))
            .accessibilityLabel("Season \(season)")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            Text("\(watched)/\(episodes.count)")
                .font(layout == .tabs ? .subheadline : nil)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            if hasAired || watched > 0 {
                Button(isWatched ? "Mark Unwatched" : "Mark Watched") {
                    withAnimation {
                        show.setSeasonWatched(season, !isWatched)
                        didMark(!isWatched)
                    }
                }
                .font(layout == .tabs ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                .frame(minHeight: layout == .tabs ? 44 : nil)
                .textCase(nil)
                .buttonStyle(.borderless)
                .moduleTint()
                .accessibilityLabel(isWatched ? "Mark Season \(season) Unwatched" : "Mark Season \(season) Watched")
            }
        }
    }
}

/// The circle ticks the episode; the rest of the row opens it.
private struct EpisodeRow: View {
    @Bindable var episode: Episode
    @Environment(\.moduleLayout) private var layout

    var body: some View {
        HStack(spacing: 10) {
            Button {
                episode.toggleWatched()
                // Ticking the first episode should stop the show claiming you
                // haven't started it, and unticking the last should stop it
                // claiming you finished.
                episode.show?.refreshStatus()
            } label: {
                Image(systemName: episode.isWatched ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(episode.isWatched ? AnyShapeStyle(.moduleAccent) : AnyShapeStyle(LayoutColor(phone: Look.ring, mac: .secondary)))
                    .frame(minWidth: layout == .tabs ? 32 : nil, minHeight: layout == .tabs ? 44 : nil)
                    .contentShape(Rectangle())
            }
            // Borderless, or the list makes the whole row the button and a
            // tap anywhere ticks it instead of opening the episode.
            .buttonStyle(.borderless)
            .disabled(!episode.hasAired() && !episode.isWatched)
            .accessibilityLabel(episode.isWatched ? "Mark \(episode.code) unwatched" : "Mark \(episode.code) watched")

            NavigationLink {
                EpisodeDetailView(episode: episode)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(episode.code)\(episode.name.isEmpty ? "" : " · \(episode.name)")")
                        .foregroundStyle(.primary)
                        .font(.subheadline)
                    if let airDate = episode.airDate {
                        Text(episode.hasAired()
                             ? airDate.formatted(.dateTime.month().day().year())
                             : "Airs \(airDate.formatted(.dateTime.month().day().year()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No air date")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .opacity(episode.hasAired() || episode.isWatched ? 1 : 0.5)
    }
}

private struct AddEpisodeView: View {
    let show: Show
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var seasonNumber = 1
    @State private var episodeNumber = 1
    @State private var name = ""
    @State private var hasAirDate = false
    @State private var airDate = Date.now

    var body: some View {
        SheetStack {
            ModuleForm {
                Stepper("Season \(seasonNumber)", value: $seasonNumber, in: 1...50)
                Stepper("Episode \(episodeNumber)", value: $episodeNumber, in: 1...200)
                TextField("Title (optional)", text: $name)
                Toggle("Has air date", isOn: $hasAirDate)
                if hasAirDate {
                    DatePicker("Air date", selection: $airDate, displayedComponents: .date)
                }
            }
            .phonePage()
            .navigationTitle("Add Episode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let episode = Episode(
                            name: name,
                            seasonNumber: seasonNumber,
                            episodeNumber: episodeNumber,
                            airDate: hasAirDate ? airDate : nil
                        )
                        episode.show = show
                        modelContext.insert(episode)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
