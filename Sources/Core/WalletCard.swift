// SPDX-License-Identifier: GPL-3.0-only
//
//  WalletCard.swift
//  从 /private/var/mobile/Library/Passes/Cards 里读到的一张钱包卡。
//

import Foundation

struct WalletCard: Identifiable, Hashable {
    let id: String            // pass id / 文件名（不含 .pkpass）
    let directory: String     // 绝对路径
    var organization: String
    var title: String
    var network: String
    var passType: String
    var thumbnailPNG: Data?
    var appliedAt: Date?      // 本 App 写入过的时间
    var artworkHash: String   // 当前卡面 @3x 的短哈希，用于确认写没写进去
    var style: String = ""    // pass.json 样式键：generic/posterGeneric/storeCard/…
    var artSize: CGSize? = nil // 主卡面原图尺寸；凭证卡为竖版，横版卡多为 1536×969

    /// 凭证类样式（posterGeneric/generic）卡面为竖版显示。
    var isPortraitStyle: Bool { style == "posterGeneric" || style == "generic" }

    /// 裁切用的目标尺寸：跟随原图；但凭证卡若已被旧版写成横版图，
    /// 交换宽高恢复竖版，避免继续按横版裁切。无原图时凭证卡用
    /// posterGeneric 官方 artwork 比例 1074×1344，其余回退横版。
    var outputArtSize: CGSize? {
        if let artSize, artSize.width > 0, artSize.height > 0 {
            if isPortraitStyle, artSize.width > artSize.height {
                return CGSize(width: artSize.height, height: artSize.width)
            }
            return artSize
        }
        return isPortraitStyle ? CGSize(width: 1074, height: 1344) : nil
    }

    var artAspect: CGFloat {
        guard let size = outputArtSize else { return 1536.0 / 969.0 }
        return size.width / size.height
    }

    var isPortraitArt: Bool { artAspect < 1 }

    var displayName: String {
        if !title.isEmpty { return title }
        if !organization.isEmpty { return organization }
        return id
    }

    var subtitle: String {
        var parts: [String] = []
        if !organization.isEmpty { parts.append(organization) }
        if !network.isEmpty { parts.append(network) }
        if appliedAt != nil { parts.append("已换卡面") }
        return parts.joined(separator: " · ")
    }
}

struct BackupEntry: Identifiable, Hashable {
    let id: String            // 目录名
    let cardID: String
    let cardName: String
    let createdAt: Date
    let fileCount: Int
    let direction: String     // flash / restore
}
