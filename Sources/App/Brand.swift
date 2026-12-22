// SPDX-License-Identifier: GPL-3.0-only
//
//  Brand.swift
//  App name and links. L() lives in Foundation/Localization.swift.
//

import Foundation

enum Brand {
    static let name = "Samae"
    static let developer = "Mikasa-san"
    static let github = URL(string: "https://github.com/Mikasa-san/Samae")!
    static let issues = URL(string: "https://github.com/Mikasa-san/Samae/issues")!
    static let discord = URL(string: "https://discord.gg/RXvDMtuXsD")!
    static let paypal = URL(string: "https://www.paypal.me/hitoris")!
    static let releases = URL(string: "https://github.com/Mikasa-san/Samae/releases")!
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/Mikasa-san/Samae/releases/latest")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    /// Upstream compatibility string, kept in one place.
    static let osRange = "iOS 26.0 – 27.3 RC"
}
