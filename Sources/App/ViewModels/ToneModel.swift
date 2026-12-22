// SPDX-License-Identifier: GPL-3.0-only
//
//  ToneModel.swift
//  ViewModel layer: split out of Core/ToneStore.swift (pure move).
//

import Foundation
import Combine

@MainActor
final class ToneModel: ObservableObject {
    @Published var silenced: Bool?
    @Published var locked: Bool?
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?

    var accessMethod: String { ToneStore.shared.accessMethod }
    var hasBackup: Bool { ToneStore.shared.hasBackup }

    func refresh() async {
        guard !busy else { return }
        let store = ToneStore.shared
        let snap: (Bool, Bool) = await Task.detached { (store.isSilenced(), store.isLocked()) }.value
        silenced = snap.0
        locked = snap.1
    }

    private func run(_ title: String, _ body: @escaping (@escaping (String) -> Void) throws -> Void,
                     success: String) async {
        guard !busy else { return }
        busy = true; busyTitle = title; log = []
        let collector = LineCollector(tag: "tones")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try body { collector.add($0) }; return .success(()) }
            catch { collector.add("❌ \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success: alertMessage = success
        case .failure(let error): alertMessage = L("Failed: ") + error.localizedDescription
        }
        await refresh()
    }

    func silence() async {
        await run(L("Silencing tones…"),
                  { log in try ToneStore.shared.silence(log: log) },
                  success: L("The recording tones are now silent."))
    }

    func restore() async {
        await run(L("Restoring tones…"),
                  { log in try ToneStore.shared.restore(log: log) },
                  success: L("The original recording tones were restored."))
    }

    func setLocked(_ value: Bool) async {
        await run(value ? L("Locking files…") : L("Unlocking files…"),
                  { log in try ToneStore.shared.setLocked(value, log: log) },
                  success: value ? L("Tone files locked.") : L("Tone files unlocked."))
    }
}
