// SPDX-License-Identifier: GPL-3.0-only
//
//  SamaeLog.swift
//  Foundation layer: session log shared by Core, App and Widgets.
//

import Foundation
import Combine

@MainActor
final class SamaeLog: ObservableObject {
    nonisolated static let shared = SamaeLog()

    @Published private(set) var lines: [String] = []
    private let capacity = 6000
    nonisolated(unsafe) private var observer: NSObjectProtocol?

    nonisolated private init() {
        // The hotd0g access layer forwards every step over this notification
        // (connected / bootstrap / carrier / grant / lease …), so the session
        // log captures the full access sequence.
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("CardFace.access.log"),
            object: nil,
            queue: nil
        ) { note in
            guard let message = note.userInfo?["message"] as? String else { return }
            SamaeLog.shared.append("[hotd0g] \(message)")
        }
    }

    nonisolated private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// Append one line from any thread.
    @MainActor private var lastBody: String = ""
    @MainActor private var repeatCount: Int = 0

    nonisolated func append(_ text: String) {
        let stamp = Self.formatter.string(from: .now)
        Task { @MainActor in
            // Collapse endless repetition (common for MCM retry spam) into a
            // single line with a running count. This keeps the startup info
            // visible in the exported log instead of being pushed out.
            if !self.lines.isEmpty, self.lastBody == text {
                self.repeatCount += 1
                self.lines[self.lines.count - 1] =
                    "[\(stamp)] \(text)   (\u{00D7}\(self.repeatCount + 1))"
                return
            }
            self.repeatCount = 0
            self.lastBody = text
            self.lines.append("[\(stamp)] \(text)")
            if self.lines.count > self.capacity {
                self.lines.removeFirst(self.lines.count - self.capacity)
            }
        }
    }

    func clear() { lines.removeAll() }

    var text: String { lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n") }
}
