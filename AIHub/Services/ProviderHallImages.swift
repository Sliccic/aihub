import Foundation
import UIKit

/// 分组检测图片 —— 网页的 `gallery-grid` / `preview-ring`。
///
/// - `GET /api/v2/public/providers/{id}/images` → 该分组最近 36 张（6×6 网格的来源）
/// - `GET /api/v2/public/providers/media?group_ids=a,b&limit=` → 每个分组 1 条最新
///
/// 图片地址是 `/api/v1/public/model-detection-artifacts/<token>/preview`，
/// **需要 Bearer**，所以不能直接用 `AsyncImage`（无 header 会 401）。
struct ProviderImage: Identifiable {
    let id: String
    let groupID: Int64?
    let publishedAt: String?
    let previewPath: String?
    let fullPath: String?
    let title: String?
    let verification: String?
    let combinedState: String?

    var previewURL: URL? { ProviderImage.absolute(previewPath) ?? ProviderImage.absolute(fullPath) }
    var fullURL: URL? { ProviderImage.absolute(fullPath) ?? ProviderImage.absolute(previewPath) }

    var passed: Bool { (verification ?? "").lowercased() == "passed" }

    static func absolute(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return URL(string: APIClient.siteBaseURL.absoluteString + path)
    }

    static func parse(_ dict: [String: Any], groupID: Int64?) -> ProviderImage? {
        let presentation = dict["presentation"] as? [String: Any]
        let image = presentation?["image"] as? [String: Any]
        let titleDict = image?["title"] as? [String: Any]
        let combined = dict["combined"] as? [String: Any]
        guard let id = ProviderHallParser.str(dict["id"]) ?? ProviderHallParser.str(presentation?["result_id"]) else {
            return nil
        }
        return ProviderImage(id: id,
                             groupID: groupID ?? ProviderHallParser.int(dict["group_id"]).map(Int64.init),
                             publishedAt: ProviderHallParser.str(dict["published_at"]),
                             previewPath: ProviderHallParser.str(image?["preview_url"]),
                             fullPath: ProviderHallParser.str(image?["url"]),
                             title: ProviderHallParser.str(titleDict?["zh"]) ?? ProviderHallParser.str(titleDict?["en"]),
                             verification: ProviderHallParser.str(dict["verification"]),
                             combinedState: ProviderHallParser.str(combined?["state"]))
    }
}

enum ProviderHallImages {
    /// 分组最近 36 张检测图（详情页画廊 / 卡片网格）。
    static func images(groupID: Int64) async throws -> [ProviderImage] {
        let payload = try await APIClient.shared.request("GET",
                                                        "/public/providers/\(groupID)/images",
                                                        base: APIClient.apiV2Prefix)
        guard let data = payload as? [String: Any],
              let items = data["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { ProviderImage.parse($0, groupID: groupID) }
    }

    /// 一次取多个分组各 1 条最新图片（大厅卡片的缩略图，最多 50 个分组）。
    static func latestMedia(groupIDs: [Int64], limit: Int = 2) async throws -> [Int64: ProviderImage] {
        let ids = Array(groupIDs.prefix(50))
        guard !ids.isEmpty else { return [:] }
        let payload = try await APIClient.shared.request(
            "GET", "/public/providers/media",
            query: [URLQueryItem(name: "group_ids", value: ids.map(String.init).joined(separator: ",")),
                    URLQueryItem(name: "limit", value: String(limit))],
            base: APIClient.apiV2Prefix)
        guard let data = payload as? [String: Any],
              let items = data["items"] as? [[String: Any]] else { return [:] }
        var result: [Int64: ProviderImage] = [:]
        for item in items {
            let groupID = ProviderHallParser.int(item["group_id"]).map(Int64.init)
            guard let media = item["media"] as? [String: Any],
                  let image = ProviderImage.parse(media, groupID: groupID) else { continue }
            if let groupID, result[groupID] == nil { result[groupID] = image }
        }
        return result
    }

    // MARK: 带 Bearer 的图片下载 + 内存缓存

    private static let cache = NSCache<NSString, UIImage>()

    static func cached(_ path: String) -> UIImage? {
        cache.object(forKey: path as NSString)
    }

    static func loadImage(path: String, maxPixel: CGFloat = 900) async -> UIImage? {
        if let hit = cached(path) { return hit }
        guard let url = ProviderImage.absolute(path) else { return nil }
        var request = URLRequest(url: url)
        request.setValue(APIClient.userAgent, forHTTPHeaderField: "User-Agent")
        if let token = TokenStore.shared.accessToken, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let image = UIImage(data: data) else { return nil }
            let scaled = image.downscaled(maxPixel: maxPixel)
            cache.setObject(scaled, forKey: path as NSString)
            return scaled
        } catch {
            return nil
        }
    }
}

private extension UIImage {
    func downscaled(maxPixel: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxPixel else { return self }
        let ratio = maxPixel / longest
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
