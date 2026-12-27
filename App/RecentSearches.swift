import SwiftUI

/// The last searches: a row on Apple TV, a list on iPhone and iPad. Selecting one searches again.
struct RecentSearches: View {
    let model: SearchModel
    let onSelect: (String) -> Void

    var body: some View {
        #if os(tvOS)
            VStack(alignment: .leading, spacing: 16) {
                title
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 32) {
                        ForEach(model.recentSearches, id: \.self) { query in
                            Button(query) { onSelect(query) }
                        }
                        Button("Clear Recent Searches", systemImage: "trash", action: model.clearRecentSearches)
                    }
                    .padding(.vertical, 24) // room for the focused button's lift
                }
                .scrollClipDisabled()
            }
            .focusSection()
        #else
            VStack(alignment: .leading, spacing: 16) {
                title
                ForEach(model.recentSearches, id: \.self) { query in
                    Button {
                        onSelect(query)
                    } label: {
                        Label(query, systemImage: "clock")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Button("Clear Recent Searches", role: .destructive, action: model.clearRecentSearches)
                    .font(.subheadline)
            }
            .padding(.horizontal)
        #endif
    }

    private var title: some View {
        Text("Recent Searches")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}
