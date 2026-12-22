// SPDX-License-Identifier: GPL-3.0-only
//
//  SpringBoardModel.swift
//  ViewModel layer: split out of Core/SpringBoard.swift (pure move).
//

import Foundation
import Combine

@MainActor
final class SpringBoardModel: ObservableObject {
    /// Desired on/off state per key, seeded from disk.
    @Published var state: [String: Bool] = [:]
    /// Desired slider value (in the tweak's own units) per slider-tweak key.
    @Published var sliderValues: [String: Double] = [:]
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var loaded = false
    @Published var diagnostics = ""
    /// Set when an apply succeeded, so the view can offer a NeoSpring respring.
    @Published var suggestRespring = false

    private var baseline: [String: Bool] = [:]
    private var baselineSliders: [String: Double] = [:]
    /// Explicit-default bool keys that are not yet present on disk, so Apply
    /// writes them even when the toggle still shows the default value.
    /// Three-state values for explicit tri-state keys: "unset" / "true" / "false".
    @Published var explicitState: [String: String] = [:]
    private var baselineExplicit: [String: String] = [:]
    /// Free-text values per text-field tweak, seeded from disk.
    @Published var textValues: [String: String] = [:]
    private var baselineText: [String: String] = [:]

    var accessMethod: String { PlistStore.shared.accessMethod }
    var hasBackup: Bool { PlistDomain.allCases.contains { PlistStore.shared.hasBackup($0) } }

    func hasBackup(for domains: Set<PlistDomain>) -> Bool {
        domains.contains { PlistStore.shared.hasBackup($0) }
    }

    var dirty: Bool { state != baseline }

    func isDirty(for domains: Set<PlistDomain>) -> Bool {
        SBCatalog.availableTweaks(for: domains).contains { tweak in
            if tweak.textField {
                return (textValues[tweak.key] ?? "") != (baselineText[tweak.key] ?? "")
            }
            if tweak.explicitTriState {
                return (explicitState[tweak.key] ?? "unset") != (baselineExplicit[tweak.key] ?? "unset")
            }
            if state[tweak.key] != baseline[tweak.key] { return true }
            if tweak.slider != nil, state[tweak.key] == true,
               sliderValues[tweak.key] != baselineSliders[tweak.key] { return true }
            return false
        }
    }

    func load() async {
        guard !loaded else { return }
        let store = PlistStore.shared
        let activeDomains = Array(Set(SBCatalog.availableTweaks.map(\.domain)))
        let (snapshot, sliders, texts, explicit): ([String: Bool], [String: Double], [String: String], [String: String]) = await Task.detached {
            var result: [String: Bool] = [:]
            var sliderResult: [String: Double] = [:]
            var textResult: [String: String] = [:]
            var explicitResult: [String: String] = [:]
            for domain in activeDomains {
                let dict = store.dictionary(for: domain)
                for tweak in SBCatalog.tweaks(for: domain) {
                    if tweak.textField {
                        if tweak.numericField, let n = dict[tweak.effectiveKey] as? NSNumber {
                            textResult[tweak.key] = n.stringValue
                        } else {
                            textResult[tweak.key] = dict[tweak.effectiveKey] as? String ?? ""
                        }
                        continue
                    }
                    if tweak.explicitTriState {
                        if let v = dict[tweak.effectiveKey] as? Bool { explicitResult[tweak.key] = v ? "true" : "false" }
                        else { explicitResult[tweak.key] = "unset" }
                        continue
                    }
                    if let spec = tweak.slider {
                        result[tweak.key] = dict[tweak.effectiveKey] != nil
                        if let raw = dict[tweak.effectiveKey] as? NSNumber {
                            sliderResult[tweak.key] = (raw.doubleValue / spec.secondsMultiplier)
                                .clamped(spec.minValue, spec.maxValue)
                        } else {
                            sliderResult[tweak.key] = spec.defaultValue
                        }
                    } else if tweak.onValue != nil {
                        result[tweak.key] = dict[tweak.effectiveKey] != nil
                    } else {
                        result[tweak.key] = (dict[tweak.effectiveKey] as? Bool) ?? false
                    }
                }
            }
            return (result, sliderResult, textResult, explicitResult)
        }.value
        state = snapshot
        baseline = snapshot
        explicitState = explicit
        baselineExplicit = explicit
        sliderValues = sliders
        baselineSliders = sliders
        textValues = texts
        baselineText = texts
        loaded = true
        SamaeLog.shared.append("[springboard] loaded \(snapshot.count) toggles from system plists")
    }

    func apply(domains: Set<PlistDomain> = Set(PlistDomain.allCases)) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Applying changes…")
        log = []
        let collector = LineCollector(tag: "springboard")
        let desired = state
        let base = baseline
        let desiredSliders = sliderValues
        let baseSliders = baselineSliders
        let desiredText = textValues
        let baseText = baselineText
        let desiredExplicit = explicitState
        let baseExplicit = baselineExplicit
        let store = PlistStore.shared
        let targetDomains = PlistDomain.allCases.filter { domains.contains($0) }

        let result: Result<(reboot: Bool, globalOff: Bool, reverted: Bool), Error> = await Task.detached(priority: .userInitiated) {
            do {
                // Only .GlobalPreferences is cached by cfprefsd across the whole
                // system and needs a full reboot; every other domain is picked
                // up by a SpringBoard restart. Track whether a global write
                // happened so Apply can suggest the lighter respring otherwise.
                var touchedGlobal = false
                // A GlobalPreferences key turned OFF this apply: cfprefsd re-flushes
                // its cached (old) value over a bare removal, so the UI must tell
                // the user to force-restart promptly rather than wait.
                var globalOff = false
                // Accumulate changes per domain first so a tweak can also mirror
                // its key into another domain (e.g. .globalPreferences) even when
                // that domain is iterated earlier.
                var perDomain: [PlistDomain: [String: Any?]] = [:]
                func stage(_ value: Any?, forKey key: String, in domain: PlistDomain) {
                    // updateValue keeps an explicit nil in the dictionary; a plain
                    // subscript assignment of nil would drop the key.
                    perDomain[domain, default: [:]].updateValue(value, forKey: key)
                }
                for domain in targetDomains {
                    for tweak in SBCatalog.tweaks(for: domain) {
                        let targets = [domain] + tweak.mirrorDomains
                        if tweak.textField {
                            guard (desiredText[tweak.key] ?? "") != (baseText[tweak.key] ?? "") else { continue }
                            let v = (desiredText[tweak.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let value: Any?
                            if v.isEmpty {
                                value = Optional<Any>.none
                            } else if tweak.numericField, let n = Int(v) {
                                value = NSNumber(value: n)
                            } else {
                                value = v
                            }
                            for d in targets { stage(value, forKey: tweak.effectiveKey, in: d) }
                            continue
                        }
                        if tweak.explicitTriState {
                            let want = desiredExplicit[tweak.key] ?? "unset"
                            guard want != (baseExplicit[tweak.key] ?? "unset") else { continue }
                            let value: Any?
                            switch want {
                            case "true": value = true
                            case "false": value = false
                            default: value = Optional<Any>.none
                            }
                            for d in targets { stage(value, forKey: tweak.effectiveKey, in: d) }
                            continue
                        }
                        let toggleChanged = desired[tweak.key] != base[tweak.key]
                        let sliderChanged = tweak.slider != nil && desired[tweak.key] == true
                            && desiredSliders[tweak.key] != baseSliders[tweak.key]
                        guard toggleChanged || sliderChanged else { continue }
                        if desired[tweak.key] == true {
                            let value: Any?
                            if let spec = tweak.slider {
                                let minutes = (desiredSliders[tweak.key] ?? spec.defaultValue)
                                    .clamped(spec.minValue, spec.maxValue)
                                value = spec.isFloat
                                    ? (minutes * spec.secondsMultiplier)
                                    : Int((minutes * spec.secondsMultiplier).rounded())
                            } else {
                                value = tweak.onValue ?? true
                            }
                            for d in targets {
                                stage(value, forKey: tweak.effectiveKey, in: d)
                                for extra in tweak.companionKeys { stage(true, forKey: extra, in: d) }
                            }
                        } else {
                            // For a plain boolean toggle, write an explicit false
                            // instead of removing the key: cfprefsd caches the
                            // domain and re-flushes its old value over a bare
                            // removal, so an unambiguous false on disk survives the
                            // force-restart. Sliders / custom onValue keep removal,
                            // since false is not their "off".
                            let offValue: Any? = (tweak.slider == nil && tweak.onValue == nil)
                                ? false : Optional<Any>.none
                            for d in targets {
                                stage(offValue, forKey: tweak.effectiveKey, in: d)
                                for extra in tweak.companionKeys { stage(offValue, forKey: extra, in: d) }
                                if d == .globalPreferences { globalOff = true }
                            }
                        }
                    }
                }
                var reverted = false
                for domain in PlistDomain.allCases {
                    guard let changes = perDomain[domain], !changes.isEmpty else { continue }
                    if try store.write(domain, changes: changes, log: { collector.add($0) }) { reverted = true }
                    if domain == .globalPreferences { touchedGlobal = true }
                }
                return .success((touchedGlobal, globalOff, reverted))
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value

        busy = false
        log = collector.snapshot
        switch result {
        case .success(let flags):
            let requiresReboot = flags.reboot
            for tweak in SBCatalog.availableTweaks(for: domains) {
                if tweak.textField {
                    baselineText[tweak.key] = textValues[tweak.key] ?? ""
                    continue
                }
                if tweak.explicitTriState {
                    baselineExplicit[tweak.key] = explicitState[tweak.key] ?? "unset"
                    continue
                }
                baseline[tweak.key] = desired[tweak.key]
                if tweak.slider != nil { baselineSliders[tweak.key] = desiredSliders[tweak.key] }
            }
            suggestRespring = !requiresReboot
            if flags.reverted {
                suggestRespring = false
                alertMessage = L("iOS wrote the old values back right after saving \u{2014} the system reverted the change. Force-restart your device now; if it keeps reverting, apply once more.")
            } else if requiresReboot && flags.globalOff {
                alertMessage = L("Turned options off and verified on disk. Force-restart your device now \u{2014} don\u{2019}t respring and don\u{2019}t wait, or iOS may write the old values back.")
            } else if requiresReboot {
                alertMessage = L("Saved to GlobalPreferences and verified on disk. Wait 1–2 minutes for the change to settle, then force-restart your device (don\u{2019}t respring) to apply it.")
            } else {
                alertMessage = L("Changes written. Refresh SpringBoard to apply them.")
            }
        case .failure(let error):
            suggestRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal(domains: Set<PlistDomain> = Set(PlistDomain.allCases)) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
        log = []
        let collector = LineCollector(tag: "springboard")
        let store = PlistStore.shared
        let targetDomains = PlistDomain.allCases.filter { domains.contains($0) && store.hasBackup($0) }
        let result: Result<Bool, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var touchedGlobal = false
                for domain in targetDomains {
                    _ = try store.restore(domain, log: { collector.add($0) })
                    if domain == .globalPreferences { touchedGlobal = true }
                }
                return .success(touchedGlobal)
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let requiresReboot):
            loaded = false
            await load()
            suggestRespring = !requiresReboot
            if requiresReboot {
                alertMessage = L("Original GlobalPreferences restored and verified on disk. Wait 1–2 minutes, then force-restart your device (don\u{2019}t respring) to apply it.")
            } else {
                alertMessage = L("Original preferences restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            suggestRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Running diagnostics…")
        let text = await Task.detached { PlistStore.shared.diagnostics() }.value
        diagnostics = text
        busy = false
    }
}

private extension Double {
    func clamped(_ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, self)) }
}
