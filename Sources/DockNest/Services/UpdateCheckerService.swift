import AppKit
import CryptoKit
import Foundation

struct ReleaseUpdateInfo: Equatable, Sendable {
    let version: String
    let tagName: String
    let releasePageURL: URL
    let dmgAssetName: String?
    let dmgDownloadURL: URL?
    let expectedSHA256: String?
    let releaseNotesSummary: String
}

enum UpdateCheckOutcome: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case available(ReleaseUpdateInfo)
    case downloading(progress: Double, version: String)
    case downloadedAndVerified(fileURL: URL, version: String)
    case failed(String)
}

/// Native, zero-dependency GitHub Releases updater with SemVer comparison & SHA-256 DMG verification.
enum UpdateCheckerService {
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/Yueyuyu/DockNest/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/Yueyuyu/DockNest/releases")!

    static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "", options: [.anchored, .caseInsensitive])
            ?? "0.5.1"
    }

    /// Strict semantic version comparison (`"0.5.0" > "0.4.10"`).
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let lhs = parseVersion(candidate)
        let rhs = parseVersion(current)
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    static func parseVersion(_ raw: String) -> [Int] {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "", options: [.anchored, .caseInsensitive])
        let mainPart = cleaned.split(separator: "-", maxSplits: 1).first.map(String.init) ?? cleaned
        return mainPart.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// Extracts a 64-char hex SHA-256 checksum matching `assetName` (or first hex SHA-256 in the checksum section).
    static func extractExpectedSHA256(from releaseBody: String, assetName: String?) -> String? {
        let lines = releaseBody.components(separatedBy: .newlines)
        var fallbackHex: String?
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
            guard let first = parts.first, first.count == 64,
                  first.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) || ("A"..."F").contains($0) }) else {
                continue
            }
            let hex = String(first).lowercased()
            if let assetName, parts.count >= 2, String(parts[1]).hasSuffix(assetName) {
                return hex
            }
            if fallbackHex == nil {
                fallbackHex = hex
            }
        }
        return fallbackHex
    }

    static func parseReleaseJSON(_ data: Data, hostArch: String = currentArch()) throws -> ReleaseUpdateInfo {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String else {
            throw NSError(domain: "DockNest.Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid GitHub release payload"])
        }
        let version = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "", options: [.anchored, .caseInsensitive])
        let pageURL = (obj["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPageURL
        let body = (obj["body"] as? String) ?? ""

        let assets = (obj["assets"] as? [[String: Any]]) ?? []
        let dmgAssets: [(name: String, url: URL)] = assets.compactMap { item in
            guard let name = item["name"] as? String,
                  name.lowercased().hasSuffix(".dmg"),
                  let urlStr = item["browser_download_url"] as? String,
                  let url = URL(string: urlStr) else { return nil }
            return (name, url)
        }

        // Prefer universal DMG -> matching host arch DMG -> any DMG
        let chosen = dmgAssets.first(where: { $0.name.lowercased().contains("universal") })
            ?? dmgAssets.first(where: { $0.name.lowercased().contains(hostArch.lowercased()) })
            ?? dmgAssets.first

        let sha = extractExpectedSHA256(from: body, assetName: chosen?.name)
        let summary = body
            .components(separatedBy: "---")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return ReleaseUpdateInfo(
            version: version,
            tagName: tag,
            releasePageURL: pageURL,
            dmgAssetName: chosen?.name,
            dmgDownloadURL: chosen?.url,
            expectedSHA256: sha,
            releaseNotesSummary: summary
        )
    }

    static func checkForUpdates(
        currentVersion: String = currentAppVersion,
        completion: @escaping @Sendable (UpdateCheckOutcome) -> Void
    ) {
        var req = URLRequest(url: latestReleaseAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("DockNest/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failed(error.localizedDescription))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failed("HTTP \(http.statusCode)"))
                return
            }
            guard let data else {
                completion(.failed("Empty response"))
                return
            }
            do {
                let info = try parseReleaseJSON(data)
                if isNewer(info.version, than: currentVersion) {
                    completion(.available(info))
                } else {
                    completion(.upToDate(currentVersion: currentVersion))
                }
            } catch {
                completion(.failed(error.localizedDescription))
            }
        }.resume()
    }

    static func downloadAndVerifyDMG(
        info: ReleaseUpdateInfo,
        completion: @escaping @Sendable (UpdateCheckOutcome) -> Void
    ) {
        guard let url = info.dmgDownloadURL, let name = info.dmgAssetName else {
            NSWorkspace.shared.open(info.releasePageURL)
            completion(.available(info))
            return
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        req.setValue("DockNest/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.downloadTask(with: req) { tempURL, response, error in
            if let error {
                completion(.failed(error.localizedDescription))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failed("Download HTTP \(http.statusCode)"))
                return
            }
            guard let tempURL else {
                completion(.failed("Missing downloaded file"))
                return
            }

            do {
                let fileData = try Data(contentsOf: tempURL)
                if let expected = info.expectedSHA256 {
                    let digest = SHA256.hash(data: fileData)
                    let actual = digest.map { String(format: "%02x", $0) }.joined()
                    guard actual.lowercased() == expected.lowercased() else {
                        completion(.failed("SHA-256 mismatch"))
                        return
                    }
                }
                let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                let destURL = downloadsDir.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                completion(.downloadedAndVerified(fileURL: destURL, version: info.version))
            } catch {
                completion(.failed(error.localizedDescription))
            }
        }.resume()
    }

    static func currentArch() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "universal"
        #endif
    }
}
