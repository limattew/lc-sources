// SPDX-License-Identifier: GPL-3.0-only
//
//  AppModel.swift
//

import Foundation
import SwiftUI
import UIKit

final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    private let tag: String

    init(tag: String = "samae") { self.tag = tag }

    func add(_ line: String) {
        lock.lock(); lines.append(line); lock.unlock()
        NSLog("[Samae] %@", line)
        SamaeLog.shared.append("[\(tag)] \(line)")
    }

    var snapshot: [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var cards: [WalletCard] = []
    @Published var backups: [BackupEntry] = []
    @Published var errorText: String?
    @Published var alertMessage: String?
    @Published var log: [String] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var diagnostics = ""
    @Published var isRespringing = false
    /// True when no carrier folder has been chosen yet (blobswap route).
    @Published var needsCarrier = false
    @Published var carrierPath: String?
    @Published var accessTestResult: String?
    @Published var carrierError: String?

    /// Present the WebKit-based NeoSpring respring (ported from GestaltX).
    func respring() {
        guard !isRespringing else { return }
        SamaeLog.shared.append("[springboard] respring requested (NeoSpring)")
        isRespringing = true
    }

    var cardsRoot: String? { CardStore.shared.cardsRoot }
    var accessMethod: String { CardStore.shared.accessMethod }
    var hasCarrier: Bool { carrierPath != nil }
    /// Whether file access actually works now — a carrier, an imported token, or
    /// an unsandboxed build all count, so the Access row can show "connected".
    var accessReady: Bool {
        carrierPath != nil || Hotd0g.isUnsandboxed || Hotd0g.hasBroadToken || Hotd0g.carrierHasFpid
    }
    var carrierDetail: String {
        if Hotd0g.isUnsandboxed { return L("Full access — no sandbox") }
        if Hotd0g.hasBroadToken { return L("Connected via sandbox token") }
        if let carrierPath { return carrierPath }
        if Hotd0g.carrierHasFpid { return L("Connected automatically") }
        if MCMExploit.isActive { return L("MCM token active for MobileGestalt only") }
        return L("Pick any folder under On My iPhone")
    }

    func rescan(showSpinner: Bool = true) async {
        if showSpinner { busy = true; busyTitle = L("Scanning Wallet…") }
        defer { busy = false }
        let store = CardStore.shared
        let result: Result<[WalletCard], Error> = await Task.detached(priority: .userInitiated) {
            do { return .success(try store.scan()) } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let cards):
            self.cards = cards
            self.errorText = nil
            SamaeLog.shared.append("[wallet] scan: \(cards.count) cards via \(store.accessMethod)")
        case .failure(let error):
            self.errorText = error.localizedDescription
            SamaeLog.shared.append("[wallet] scan failed: \(error.localizedDescription)")
        }
        backups = await Task.detached { store.backups() }.value
    }

    func apply(pngData: Data, to card: WalletCard) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Writing") + " \(card.displayName)…"
        log = []
        let collector = LineCollector(tag: "wallet")
        let store = CardStore.shared
        let result: Result<CardStore.ApplyResult, Error> = await Task.detached(priority: .userInitiated) {
            do {
                return .success(try store.apply(pngData: pngData, to: card, log: { collector.add($0) }))
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let applied):
            alertMessage = String(format: L("Wrote %d files (sha256 %@…). Force-quit Wallet and reopen it to refresh the artwork."), applied.written, String(applied.artworkHash.prefix(12)))
        case .failure(let error):
            alertMessage = L("Failed: ") + error.localizedDescription
        }
        await rescan(showSpinner: false)
    }

    func restore(_ entry: BackupEntry) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring") + " \(entry.cardName)…"
        log = []
        let collector = LineCollector(tag: "backups")
        let store = CardStore.shared
        let result: Result<Int, Error> = await Task.detached(priority: .userInitiated) {
            do { return .success(try store.restore(backupID: entry.id, log: { collector.add($0) })) }
            catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let count):
            alertMessage = String(format: L("Restored %d files. Force-quit Wallet and reopen it to apply."), count)
        case .failure(let error):
            alertMessage = L("Restore failed: ") + error.localizedDescription
        }
        await rescan(showSpinner: false)
    }

    func deleteBackup(_ entry: BackupEntry) {
        CardStore.shared.deleteBackup(backupID: entry.id)
        backups = CardStore.shared.backups()
    }

}
