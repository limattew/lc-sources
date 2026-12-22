// SPDX-License-Identifier: GPL-3.0-only
//
//  IconThemeModel.swift
//  ViewModel layer: split out of Core/IconThemeStore.swift (pure move).
//

import Foundation
import Combine

@MainActor
final class IconThemeModel: ObservableObject {
    @Published var records: [ThemedIconRecord] = []
    @Published var homeApps: [HomeScreenApp] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var offerRespring = false
    @Published var presets: [IconThemeStore.HomePreset] = []

    var hasLayoutBackup: Bool { IconThemeStore.shared.hasLayoutBackup }

    init() {
        records = IconThemeStore.shared.loadRecords()
    }

    func refreshApps() async {
        let apps: [HomeScreenApp] = await Task.detached(priority: .userInitiated) {
            (try? IconThemeStore.shared.scanHomeScreenApps()) ?? []
        }.value
        homeApps = apps
        records = IconThemeStore.shared.loadRecords()
        presets = IconThemeStore.shared.listPresets()
    }

    func refreshPresets() { presets = IconThemeStore.shared.listPresets() }

    func savePreset(name: String) async {
        guard !busy else { return }
        busy = true; busyTitle = L("Saving Home Screen…"); log = []; offerRespring = false
        let collector = LineCollector(tag: "preset")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try IconThemeStore.shared.savePreset(name: name, log: { collector.add($0) }); return .success(()) }
            catch { return .failure(error) }
        }.value
        presets = IconThemeStore.shared.listPresets()
        busy = false; log = collector.snapshot
        switch result {
        case .success: alertMessage = L("Home Screen saved.")
        case .failure(let e): alertMessage = L("Couldn\u{2019}t save: ") + e.localizedDescription
        }
    }

    func restorePreset(_ preset: IconThemeStore.HomePreset) async {
        guard !busy else { return }
        busy = true; busyTitle = L("Restoring Home Screen…"); log = []; offerRespring = false
        let collector = LineCollector(tag: "preset")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try IconThemeStore.shared.restorePreset(name: preset.name, log: { collector.add($0) }); return .success(()) }
            catch { return .failure(error) }
        }.value
        await refreshApps()
        busy = false; log = collector.snapshot
        switch result {
        case .success:
            offerRespring = true
            alertMessage = L("Home Screen restored. Refresh SpringBoard to see it.")
        case .failure(let e):
            alertMessage = L("Couldn\u{2019}t restore: ") + e.localizedDescription
        }
    }

    func deletePreset(_ preset: IconThemeStore.HomePreset) {
        IconThemeStore.shared.deletePreset(name: preset.name)
        presets = IconThemeStore.shared.listPresets()
    }

    func apply(bundleID: String, title: String, iconPNG: Data, hideOriginal: Bool) async {
        let icon = IconImport(id: bundleID, title: title, png: iconPNG)
        await applyBatch([icon], hideOriginal: hideOriginal)
    }

    /// Serialize writes to the same layouts. Stop on failure and keep earlier records restorable.
    func applyBatch(_ icons: [IconImport], hideOriginal: Bool) async {
        guard !busy, !icons.isEmpty else { return }
        busy = true
        log = []
        offerRespring = false
        let collector = LineCollector(tag: "icons")

        // Only theme apps that are actually installed, so a large theme does not
        // create WebClips for apps the user does not own. If the install list is
        // unavailable, fall open and apply everything.
        let installed = await Task.detached(priority: .userInitiated) {
            IconThemeStore.installedBundleIDs()
        }.value
        var targets: [IconImport]
        var skipped = 0
        if installed.isEmpty {
            targets = icons
        } else {
            targets = icons.filter { installed.contains($0.id) }
            skipped = icons.count - targets.count
            if skipped > 0 { collector.add("skipped \(skipped) icon(s) for apps not installed") }
        }
        // Apps the user chose to leave untouched (Clock/Calendar update their
        // icons live, so a themed WebClip would freeze them).
        let excluded = IconThemeStore.themeSkippedBundleIDs
        if !excluded.isEmpty {
            let before = targets.count
            targets = targets.filter { !excluded.contains($0.id) }
            let n = before - targets.count
            if n > 0 {
                skipped += n
                collector.add("skipped \(n) excluded app icon(s)")
            }
        }
        guard !targets.isEmpty else {
            busy = false
            log = collector.snapshot
            alertMessage = L("None of the theme's icons match apps installed on this device.")
            return
        }

        var completed = 0
        for icon in targets {
            busyTitle = L("Applying custom icon…") + " \(completed + 1)/\(targets.count)"
            do {
                let hideLabel = UserDefaults.standard.bool(forKey: IconThemeStore.hideLabelsDefaultsKey)
                _ = try await Task.detached(priority: .userInitiated) {
                    try IconThemeStore.shared.apply(
                        bundleID: icon.id, title: icon.title, iconPNG: icon.png,
                        hideOriginal: hideOriginal, hideLabel: hideLabel, log: { collector.add($0) }
                    )
                }.value
                completed += 1
            } catch {
                let message = L("Failed: ") + icon.id + " · " + error.localizedDescription
                collector.add(message)
                alertMessage = "\(completed)/\(targets.count) · " + message
                break
            }
        }
        await refreshApps()
        busy = false
        log = collector.snapshot
        if completed == targets.count {
            offerRespring = true
            let note = skipped > 0 ? String(format: L("Applied %d icon(s); skipped %d not installed. "), completed, skipped) : ""
            alertMessage = note + L("Custom icon applied. Refresh SpringBoard to see it on your Home Screen.")
        }
    }

    func restore(_ record: ThemedIconRecord) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
        log = []
        let collector = LineCollector(tag: "icons")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                try IconThemeStore.shared.restore(record, log: { collector.add($0) })
                return .success(())
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        records = IconThemeStore.shared.loadRecords()
        switch result {
        case .success:
            offerRespring = true
            alertMessage = L("Original app icon restored. Refresh SpringBoard to apply.")
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func forceRestoreIconState() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
        log = []
        let collector = LineCollector(tag: "icons")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try IconThemeStore.shared.forceRestoreIconState(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("❌ \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        records = IconThemeStore.shared.loadRecords()
        switch result {
        case .success:
            offerRespring = true
            alertMessage = L("Icon layout restored from backup. Refresh SpringBoard or reboot to apply.")
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreAll(originalLayout: Bool) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
        log = []
        let collector = LineCollector(tag: "icons")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let store = IconThemeStore.shared
                if originalLayout {
                    try store.restoreAll(log: { collector.add($0) })
                } else {
                    for record in try store.readRecords() {
                        try store.restore(record, log: { collector.add($0) })
                    }
                }
                return .success(())
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        records = IconThemeStore.shared.loadRecords()
        switch result {
        case .success:
            offerRespring = true
            if originalLayout {
                alertMessage = L("All custom icons removed and original layout restored. Refresh SpringBoard to apply.")
            } else {
                alertMessage = L("Custom icons removed. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }
}
