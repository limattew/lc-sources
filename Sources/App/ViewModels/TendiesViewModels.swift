// SPDX-License-Identifier: GPL-3.0-only
//
//  TendiesViewModels.swift
//  ViewModel layer: split out of Core/TendiesCatalog.swift (pure move).
//

import Foundation
import Combine

/// Observable list of staged `.tendies` files the user has imported.
@MainActor
final class PosterImports: ObservableObject {
    @Published private(set) var files: [URL] = []

    init() { reload() }

    var fileNames: Set<String> { Set(files.map(\.lastPathComponent)) }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: PosterPaths.importsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        files = urls.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Copies a user-picked file into the imports folder (security-scoped safe).
    func append(_ url: URL) {
        let needsStop = url.startAccessingSecurityScopedResource()
        defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
        let dest = PosterPaths.importsDir.appendingPathComponent(url.lastPathComponent)
        if url.standardizedFileURL != dest.standardizedFileURL {
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
        }
        reload()
    }

    func remove(at offsets: IndexSet) {
        for index in offsets where files.indices.contains(index) {
            try? FileManager.default.removeItem(at: files[index])
        }
        reload()
    }

    func remove(named name: String) {
        try? FileManager.default.removeItem(at: PosterPaths.importsDir.appendingPathComponent(name))
        reload()
    }

    func clear() {
        for file in files { try? FileManager.default.removeItem(at: file) }
        reload()
    }
}

// MARK: - Catalogue view-model


@MainActor
final class TendiesVM: ObservableObject {
    private static let repoKey = "wallpaperRepoURL"
    @Published var wallpapers: [Tendies] = []
    @Published var query = ""
    @Published var loading = false
    @Published var errorMessage: String?
    @Published var downloading: Set<String> = []
    @Published var repoURL: String = UserDefaults.standard.string(forKey: TendiesVM.repoKey) ?? ""

    var usingDefaultRepo: Bool { repoURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func count(_ category: WallpaperCategory) -> Int {
        switch category {
        case .all: return wallpapers.count
        case .custom: return wallpapers.filter { $0.source != WallpaperSource.apple }.count
        case .apple: return wallpapers.filter { $0.source == WallpaperSource.apple }.count
        }
    }

    func items(category: WallpaperCategory, sort: WallpaperSort) -> [Tendies] {
        var list = wallpapers
        switch category {
        case .all: break
        case .custom: list = list.filter { $0.source != WallpaperSource.apple }
        case .apple: list = list.filter { $0.source == WallpaperSource.apple }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(q) ||
                ($0.description ?? "").localizedCaseInsensitiveContains(q) ||
                ($0.authors ?? "").localizedCaseInsensitiveContains(q) ||
                ($0.contest ?? "").localizedCaseInsensitiveContains(q)
            }
        }
        switch sort {
        case .featured:
            break // feed order: Community first, then Apple
        case .name:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .newest:
            list.sort { $0.jsonID == $1.jsonID ? $0.name < $1.name : $0.jsonID > $1.jsonID }
        case .awards:
            list = list.enumerated().sorted { a, b in
                a.element.contestRank == b.element.contestRank ? a.offset < b.offset
                    : a.element.contestRank < b.element.contestRank
            }.map(\.element)
        }
        return list
    }

    /// Groups results so the page reads as sorted sections.
    func sections(category: WallpaperCategory, sort: WallpaperSort) -> [WallpaperSection] {
        let list = items(category: category, sort: sort)
        guard !list.isEmpty else { return [] }
        switch sort {
        case .featured where category == .all:
            let custom = list.filter { $0.source != WallpaperSource.apple }
            let apple = list.filter { $0.source == WallpaperSource.apple }
            return [
                WallpaperSection(id: "community", title: L("Community"), items: custom),
                WallpaperSection(id: "apple", title: L("Apple"), items: apple),
            ].filter { !$0.items.isEmpty }
        case .awards:
            let winners = list.filter(\.isContestEntry)
            let rest = list.filter { !$0.isContestEntry }
            return [
                WallpaperSection(id: "winners", title: L("Contest winners"), items: winners),
                WallpaperSection(id: "rest", title: L("Everything else"), items: rest),
            ].filter { !$0.items.isEmpty }
        default:
            return [WallpaperSection(id: "all", title: nil, items: list)]
        }
    }

    func load() async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        let trimmed = repoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { UserDefaults.standard.removeObject(forKey: TendiesVM.repoKey) }
        else { UserDefaults.standard.set(trimmed, forKey: TendiesVM.repoKey) }
        do { wallpapers = try await TendiesService(urlString: trimmed).fetchAll() }
        catch { errorMessage = error.localizedDescription }
        loading = false
    }

    func useDefaultRepo() {
        repoURL = ""
        UserDefaults.standard.removeObject(forKey: TendiesVM.repoKey)
    }
}
