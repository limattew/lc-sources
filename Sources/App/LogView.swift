// SPDX-License-Identifier: GPL-3.0-only
//
//  LogView.swift
//  View layer: session-log screen (split out of SamaeLog.swift).
//

import SwiftUI
import UIKit

struct ShareSheet: UIViewControllerRepresentable {
    let export: TemporaryExport
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [export.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in export.cleanUp() }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct LogView: View {
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @ObservedObject private var log = SamaeLog.shared
    @State private var export: TemporaryExport?

    private func shareLog() {
        guard !log.lines.isEmpty else { return }
        let name = "Samae-session-\(Int(Date.now.timeIntervalSince1970)).log"
        export = try? TemporaryExport(data: Data(log.text.utf8), name: name)
    }

    var body: some View {
        Group {
            if log.lines.isEmpty {
                ContentUnavailableView(L("No activity yet."), systemImage: "text.alignleft")
            } else {
                // Lazy rows: a single Text with the whole log exceeds the max
                // renderable layer size once there are many lines and SwiftUI
                // blanks it to black. A List draws only the visible lines.
                List {
                    ForEach(Array(log.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 1, leading: 12, bottom: 1, trailing: 12))
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(L("Session Log"))
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { shareLog() } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(log.lines.isEmpty)
                    .accessibilityLabel(L("Share Log"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Clear")) { log.clear() }
                    .disabled(log.lines.isEmpty)
            }
        }
        .sheet(item: $export) { ShareSheet(export: $0) }
    }
}
