// SPDX-License-Identifier: GPL-3.0-only
//
//  UpdateModel.swift
//  ViewModel layer: split out of Core/UpdateChecker.swift (pure move).
//

import Foundation
import Combine

/// Publishes an available update for the UI to show as an in-app banner.
@MainActor
final class UpdateModel: ObservableObject {
    @Published var available: UpdateInfo?

    /// Checks at most every few hours, and only surfaces a version the user has
    /// not already dismissed.
    func checkIfDue(force: Bool = false) async {
        guard force || UpdateChecker.isCheckDue else { return }
        let current = Brand.version
        let info = await UpdateChecker.fetchLatest(currentVersion: current)
        UpdateChecker.markChecked()
        guard let info else { available = nil; return }
        let dismissed = UserDefaults.standard.string(forKey: "Samae.update.dismissed") ?? ""
        available = (dismissed == info.version) ? nil : info
    }

    func dismiss() {
        if let v = available?.version {
            UserDefaults.standard.set(v, forKey: "Samae.update.dismissed")
        }
        available = nil
    }
}
