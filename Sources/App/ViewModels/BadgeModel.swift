// SPDX-License-Identifier: GPL-3.0-only
//
//  BadgeModel.swift
//  ViewModel layer: split out of Core/BadgeStore.swift (pure move).
//

import Foundation
import Combine

#if !WIDGET_EXTENSION

@MainActor
final class BadgeModel: ObservableObject {
    @Published var items: [AppBadgeItem] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var suggestRespring = false
    @Published var loaded = false

    func load(force: Bool = false) async {
        guard force || !loaded else { return }
        busy = true
        busyTitle = L("Loading app badges…")
        let collector = LineCollector(tag: "badges")
        let result: Result<[AppBadgeItem], Error> = await Task.detached(priority: .userInitiated) {
            do {
                let list = try BadgeStore.shared.loadBadges { collector.add($0) }
                return .success(list)
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let list):
            items = list
            loaded = true
        case .failure(let err):
            alertMessage = L("Failed: ") + err.localizedDescription
        }
    }

    func setBadge(_ value: String, for bundleID: String) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Updating badge…")
        let collector = LineCollector(tag: "badges")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                try BadgeStore.shared.setBadge(value, for: bundleID) { collector.add($0) }
                return .success(())
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            if let idx = items.firstIndex(where: { $0.bundleID == bundleID }) {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                items[idx].badge = (trimmed == "0") ? "" : trimmed
            }
            suggestRespring = true
            alertMessage = L("Badge updated. Refresh SpringBoard to apply (or force-restart if it doesn't update).")
        case .failure(let err):
            suggestRespring = false
            alertMessage = L("Failed: ") + err.localizedDescription
        }
    }

    func clearAll() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Clearing all badges…")
        let collector = LineCollector(tag: "badges")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                try BadgeStore.shared.clearAllBadges { collector.add($0) }
                return .success(())
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            for i in items.indices { items[i].badge = "" }
            suggestRespring = true
            alertMessage = L("All badges cleared. Refresh SpringBoard to apply (or force-restart if they don't clear).")
        case .failure(let err):
            suggestRespring = false
            alertMessage = L("Failed: ") + err.localizedDescription
        }
    }
}
#endif
