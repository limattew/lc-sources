// SPDX-License-Identifier: GPL-3.0-only
//
//  TendiesCatalog.swift
//  Online .tendies wallpaper catalogue + local import storage.
//
//  Catalogue data comes from the community Nugget-Wallpapers repo (or any
//  custom feed in the same format). Downloads and imports live in the app
//  sandbox (Documents/Samae/PosterImports), so no Hotd0g access is needed
//  until the user taps Apply (see PosterStore).
//

import Foundation

// MARK: - Model

struct Tendies: Identifiable, Codable, Hashable {
    /// The feed's own numeric id. Feeds reuse these numbers, so it is NOT
    /// unique on its own — see `id`.
    let jsonID: Int
    let name: String
    let description: String?
    let url: String
    let preview: String
    let authors: String?
    let contest: String?

    /// Directory the JSON was fetched from; relative paths resolve against it.
    var base: String = "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/"
    /// Which feed the item came from ("Custom" or "Apple").
    var source: String = WallpaperSource.custom
    /// Position inside its feed, used for the default ("Featured") order.
    var order: Int = 0

    enum CodingKeys: String, CodingKey {
        case jsonID = "id", name, description, url, preview, authors, contest
    }

    /// Unique across feeds: the custom and Apple feeds share numeric ids.
    var id: String { "\(source)#\(jsonID)" }

    private func resolve(_ path: String) -> URL? {
        if let direct = URL(string: path), direct.scheme != nil { return direct }
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return URL(string: base + encoded)
    }
    var previewURL: URL? { resolve(preview) }
    var downloadURL: URL? { resolve(url) }

    /// File name used in the imports folder. Apple items are prefixed because
    /// both feeds ship files with the same name (e.g. Desert.tendies).
    var localFileName: String {
        let last = (url as NSString).lastPathComponent
        return source == WallpaperSource.apple ? "Apple-\(last)" : last
    }

    var isContestEntry: Bool { !(contest ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

    /// Lower is better: 1st, 2nd, 3rd place, then special awards.
    var contestRank: Int {
        guard let c = contest?.lowercased(), !c.isEmpty else { return Int.max }
        if c.contains("1st") { return 1 }
        if c.contains("2nd") { return 2 }
        if c.contains("3rd") { return 3 }
        return 10
    }
}

enum WallpaperSource {
    static let custom = "Custom"
    static let apple = "Apple"
}

// MARK: - Catalogue service

struct TendiesService {
    static let defaultURLs = [
        "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-custom.json",
        "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-apple.json",
    ]

    let urls: [URL]

    /// Empty string → the built-in repo (both feeds). Otherwise that single feed.
    init(urlString: String = "") {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let custom = URL(string: trimmed) {
            urls = [custom]
        } else {
            urls = TendiesService.defaultURLs.compactMap { URL(string: $0) }
        }
    }

    private static func source(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent.lowercased().contains("apple")
            ? WallpaperSource.apple : WallpaperSource.custom
    }

    private func fetch(from url: URL) async throws -> [Tendies] {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            throw URLError(.badServerResponse)
        }
        let base = url.deletingLastPathComponent().absoluteString
        let source = Self.source(for: url)
        let items = try JSONDecoder().decode([Tendies].self, from: data)
        return items.enumerated().map { index, item in
            var t = item
            t.base = base
            t.source = source
            t.order = index
            return t
        }
    }

    func fetchAll() async throws -> [Tendies] {
        if urls.count == 1 { return try await fetch(from: urls[0]).uniquedByID() }
        // Fetch feeds concurrently but keep their order (Custom first, then Apple).
        let results: [(Int, Result<[Tendies], Error>)] = await withTaskGroup(of: (Int, Result<[Tendies], Error>).self) { group in
            for (index, url) in urls.enumerated() {
                group.addTask {
                    do { return (index, .success(try await fetch(from: url))) }
                    catch { return (index, .failure(error)) }
                }
            }
            var out: [(Int, Result<[Tendies], Error>)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }
        }
        var all: [Tendies] = []
        var firstError: Error?
        for (_, result) in results {
            switch result {
            case .success(let items): all += items
            case .failure(let error): if firstError == nil { firstError = error }
            }
        }
        if all.isEmpty { throw firstError ?? URLError(.badServerResponse) }
        return all.uniquedByID()
    }
}

private extension Array where Element == Tendies {
    func uniquedByID() -> [Tendies] {
        var seen = Set<String>()
        return filter { seen.insert($0.id).inserted }
    }
}

// MARK: - Local imports

/// The folder `.tendies` packs are staged in before they are applied.
enum PosterPaths {
    static var importsDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Samae/PosterImports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

@MainActor
func downloadTendies(_ wallpaper: Tendies) async throws -> URL {
    guard let url = wallpaper.downloadURL else { throw URLError(.badURL) }
    let (data, response) = try await URLSession.shared.data(from: url)
    guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
        throw URLError(.badServerResponse)
    }
    let dest = PosterPaths.importsDir.appendingPathComponent(wallpaper.localFileName)
    try data.write(to: dest, options: .atomic)
    return dest
}

enum WallpaperCategory: String, CaseIterable, Identifiable {
    case all, custom, apple
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return L("All")
        case .custom: return L("Community")
        case .apple: return L("Apple")
        }
    }
}

enum WallpaperSort: String, CaseIterable, Identifiable {
    case featured, name, newest, awards
    var id: String { rawValue }
    var title: String {
        switch self {
        case .featured: return L("Featured")
        case .name: return L("Name (A–Z)")
        case .newest: return L("Newest first")
        case .awards: return L("Contest winners first")
        }
    }
    var systemImage: String {
        switch self {
        case .featured: return "star"
        case .name: return "textformat"
        case .newest: return "clock"
        case .awards: return "trophy"
        }
    }
}

struct WallpaperSection: Identifiable {
    let id: String
    let title: String?
    let items: [Tendies]
}
