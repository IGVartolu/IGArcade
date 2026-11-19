import UIKit
import ImageIO
import AVFoundation
import CryptoKit
import CoreTransferable
import UniformTypeIdentifiers

/// Images, screenshots and videos: decoding, caching and storage.
enum MediaStore {
    // MARK: - Memory cache

    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 160 * 1024 * 1024
        return cache
    }()

    /// Decodes straight to the needed size, so large images never sit in memory at full resolution.
    static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    static func image(data: Data?, key: String, maxPixel: CGFloat) -> UIImage? {
        guard let data else { return nil }
        let cacheKey = "\(key)-\(data.count)-\(Int(maxPixel))" as NSString
        if let cached = memory.object(forKey: cacheKey) { return cached }
        guard let image = downsample(data, maxPixel: maxPixel) else { return nil }
        memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
        return image
    }

    static func purgeMemory() {
        memory.removeAllObjects()
    }

    private static func cost(of image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 1 }
        return cg.bytesPerRow * cg.height
    }

    // MARK: - Folders

    /// Downloaded screenshots. iOS may clear this when storage is low.
    static var cacheDirectory: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Videos the user added. Kept until the user removes them.
    static var videosDirectory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Videos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Remote screenshots (disk cached, work offline once loaded)

    /// Screenshots you added yourself. Stored as "local:<file name>" so they survive app updates.
    static var screenshotsDirectory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func saveScreenshot(_ data: Data) -> String? {
        guard let processed = ImageProcessor.coverData(from: data, maxDimension: 2000) else { return nil }
        let name = "\(UUID().uuidString).jpg"
        do {
            try processed.write(to: screenshotsDirectory.appendingPathComponent(name), options: .atomic)
            return "local:\(name)"
        } catch {
            return nil
        }
    }

    static func deleteScreenshot(_ reference: String) {
        guard reference.hasPrefix("local:") else { return }
        try? FileManager.default.removeItem(at: screenshotsDirectory.appendingPathComponent(String(reference.dropFirst(6))))
    }

    /// Loads an App Store screenshot (disk cached) or one of your own ("local:").
    static func remoteImage(_ urlString: String, maxPixel: CGFloat = 1600) async -> UIImage? {
        let cacheKey = "remote-\(urlString)-\(Int(maxPixel))" as NSString
        if let cached = memory.object(forKey: cacheKey) { return cached }

        if urlString.hasPrefix("local:") {
            let file = screenshotsDirectory.appendingPathComponent(String(urlString.dropFirst(6)))
            guard let data = try? Data(contentsOf: file), let image = downsample(data, maxPixel: maxPixel) else { return nil }
            memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
            return image
        }

        let file = cacheDirectory.appendingPathComponent(hash(urlString) + ".img")
        var data = try? Data(contentsOf: file)
        if data == nil, let url = URL(string: urlString),
           let downloaded = try? await URLSession.shared.data(from: url).0 {
            data = downloaded
            try? downloaded.write(to: file, options: .atomic)
        }
        guard let data, let image = downsample(data, maxPixel: maxPixel) else { return nil }
        memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
        return image
    }

    /// Full pixel size of a remote image that remoteImage(_:) has already downloaded.
    static func remotePixelSize(_ urlString: String) -> CGSize? {
        let file = cacheDirectory.appendingPathComponent(hash(urlString) + ".img")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    private static func hash(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Videos

    /// First frame of a local video, saved to disk so it shows instantly next time.
    static func posterFrame(for videoURL: URL) async -> UIImage? {
        let cacheKey = "poster-\(videoURL.lastPathComponent)" as NSString
        if let cached = memory.object(forKey: cacheKey) { return cached }
        let file = cacheDirectory.appendingPathComponent("poster-\(videoURL.lastPathComponent).jpg")
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
            return image
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        guard let frame = try? await generator.image(at: .zero).image else { return nil }
        let image = UIImage(cgImage: frame)
        if let jpeg = image.jpegData(compressionQuality: 0.8) { try? jpeg.write(to: file, options: .atomic) }
        memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
        return image
    }

    static func videoFileURL(named name: String) -> URL? {
        guard !name.isEmpty else { return nil }
        let url = videosDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Copies a video into the app and returns its file name.
    static func importVideo(from source: URL) throws -> String {
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        let destination = videosDirectory.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: destination)
        return name
    }

    static func deleteVideo(named name: String) {
        guard let url = videoFileURL(named: name) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes videos no game refers to any more.
    static func removeOrphanVideos(keeping names: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: videosDirectory.path)) ?? []
        for file in files where !names.contains(file) {
            try? FileManager.default.removeItem(at: videosDirectory.appendingPathComponent(file))
        }
    }

    /// Deletes own videos and screenshots that no game refers to (left over from older versions or crashes).
    static func removeOrphans(videoNames: Set<String>, screenshotRefs: Set<String>) {
        removeOrphanVideos(keeping: videoNames)
        let keep = Set(screenshotRefs.filter { $0.hasPrefix("local:") }.map { String($0.dropFirst(6)) })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: screenshotsDirectory.path)) ?? []
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: screenshotsDirectory.appendingPathComponent(file))
        }
    }

    // MARK: - Storage

    static func size(of directory: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        URLCache.shared.removeAllCachedResponses()
        purgeMemory()
    }

    static func formatted(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// A video picked from Photos, copied to a temporary file.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}
