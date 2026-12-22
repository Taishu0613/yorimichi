import SwiftUI

struct UpdateHistoryScreen: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    heading(for: AppUpdate.latest)
                    changes(for: AppUpdate.latest)
                }
                .padding(.vertical, 6)
            } header: {
                PopSectionHeader(title: "最新のアップデート")
            }

            Section {
                ForEach(AppUpdate.previous) { update in
                    DisclosureGroup {
                        changes(for: update)
                    } label: {
                        heading(for: update)
                    }
                }
            } header: {
                PopSectionHeader(title: "これまでのアップデート", marker: Pop.themeSoft)
            }
        }
        .navigationTitle("アップデートのお知らせ")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func heading(for update: AppUpdate) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("バージョン \(update.version)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(update.title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func changes(for update: AppUpdate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(update.changes, id: \.self) { change in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("●")
                        .font(.caption2)
                        .foregroundStyle(Pop.theme)
                        .accessibilityHidden(true)
                    Text(change)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        UpdateHistoryScreen()
    }
}
