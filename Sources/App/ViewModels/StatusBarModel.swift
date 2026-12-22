// SPDX-License-Identifier: GPL-3.0-only
//
//  StatusBarModel.swift
//  ViewModel layer: split out of Core/StatusBarStore.swift (pure move).
//

import Foundation
import Combine

@MainActor
final class StatusBarModel: ObservableObject {
    @Published var config = StatusBarConfig()
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var diagnostics = ""
    /// Controls whether the alert offers NeoSpring respring.
    /// Must stay false after an iOS 27+ restore (respringing causes SpringBoard
    /// to write systemstatusd's cached override back to disk).
    @Published var offerRespring = false

    private var applied = StatusBarConfig()
    @Published private(set) var presets: [StatusPreset] = []
    @Published private(set) var presetError: String?

    private var presetsURL: URL {
        configURL.deletingLastPathComponent().appendingPathComponent("status-presets.json")
    }

    /// Publish only after the atomic save. A corrupt existing file must not
    /// silently become an empty preset list on the next edit.
    func replacePresets(_ values: [StatusPreset]) throws {
        guard presetError == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let checked = try PortableSettings.validated(values, archive: usesArchive)
        let data = try JSONEncoder().encode(checked)
        guard data.count <= PortableSettings.byteLimit else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        try FileManager.default.createDirectory(at: presetsURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: presetsURL, options: .atomic)
        presets = checked
    }

    /// Persisted as a file instead of UserDefaults: a respring right after
    /// Apply can drop an unsynchronised defaults write, which made the toggles
    /// come back off even though the override had applied.
    private var configURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Samae/statusBar-config.json")
    }

    private func loadConfig() -> StatusBarConfig? {
        guard let data = try? Data(contentsOf: configURL),
              let saved = try? JSONDecoder().decode(StatusBarConfig.self, from: data) else { return nil }
        return saved
    }

    private func saveConfig(_ config: StatusBarConfig) {
        try? FileManager.default.createDirectory(at: configURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    var accessMethod: String { StatusBarStore.shared.accessMethod }
    var usesArchive: Bool { StatusBarStore.shared.usesArchive }
    var hasBackup: Bool { StatusBarStore.shared.hasBackup }

    // Saved preferences can outlive the archive or come from a previous encoder.
    var canApply: Bool {
        config != applied || (usesArchive && config.hasCarrierName)
    }

    init() {
        do {
            if let data = try StoredFile.readIfPresent(presetsURL) {
                let saved = try JSONDecoder().decode([StatusPreset].self, from: data)
                presets = try PortableSettings.validated(saved, archive: usesArchive)
            }
        } catch {
            presetError = error.localizedDescription
        }
        if let saved = loadConfig() {
            config = saved
            applied = saved
        }
    }

    func apply() async {
        guard !busy else { return }
        let desired = config
        let restoringLast = desired.removesLastOverride(from: applied)
        busy = true
        busyTitle = restoringLast ? L("Restoring…") : L("Applying changes…")
        log = []
        let collector = LineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let store = StatusBarStore.shared
                if restoringLast {
                    try store.restoreActiveOverride(log: { collector.add($0) })
                } else {
                    try store.apply(desired, log: { collector.add($0) })
                }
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
            applied = desired
            saveConfig(desired)
            if restoringLast && usesArchive {
                offerRespring = false
                alertMessage = L("Original status bar restored. Restart your device without refreshing SpringBoard.")
                return
            }
            offerRespring = true
            if StatusBarStore.shared.usesArchive {
                alertMessage = L("Status bar overrides written. Refresh SpringBoard to apply. When restoring later, reboot immediately without respringing.")
            } else {
                alertMessage = L("Status bar overrides written. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Restoring…"); log = []
        let collector = LineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try StatusBarStore.shared.restore(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("❌ \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            config = StatusBarConfig()
            applied = config
            try? FileManager.default.removeItem(at: configURL)
            if StatusBarStore.shared.usesArchive {
                offerRespring = false
                alertMessage = L("Status bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd.")
            } else {
                offerRespring = true
                alertMessage = L("Status bar restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func resetArchive() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Resetting\u{2026}"); log = []
        let collector = LineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try StatusBarStore.shared.resetOverrides(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("\u{274C} \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            config = StatusBarConfig()
            applied = config
            if StatusBarStore.shared.usesArchive {
                offerRespring = false
                alertMessage = L("Status bar override deleted. Reboot your device without respringing to apply.")
            } else {
                offerRespring = true
                alertMessage = L("Status bar override deleted. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Running diagnostics…")
        diagnostics = await Task.detached { StatusBarStore.shared.diagnostics() }.value
        busy = false
    }
}
