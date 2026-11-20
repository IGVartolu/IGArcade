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

    /// Longest side of the copies kept on disk: sharp full screen on an iPad, a fraction of a 4K original.
    private static let cachedPixel: CGFloat = 2400
    /// The disk cache never grows past this; the oldest images go first.
    static let cacheLimit: Int64 = 500 * 1024 * 1024

    /// Original pixel sizes of downloaded images (for the 4K / 2K / HD badges), also for images not kept on disk.
    private static let pixelSizes = NSCache<NSString, NSValue>()

    /// Loads an online screenshot or artwork, or one of your own ("local:").
    /// `persist: false` keeps it in memory only (gallery tiles you just browse past).
    static func remoteImage(_ urlString: String, maxPixel: CGFloat = 1600, persist: Bool = true) async -> UIImage? {
        let cacheKey = "remote-\(urlString)-\(Int(maxPixel))" as NSString
        if let cached = memory.object(forKey: cacheKey) { return cached }

        if urlString.hasPrefix("local:") {
            let file = screenshotsDirectory.appendingPathComponent(String(urlString.dropFirst(6)))
            guard let data = try? Data(contentsOf: file), let image = downsample(data, maxPixel: maxPixel) else { return nil }
            memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
            return image
        }

        let name = hash(urlString)
        let file = cacheDirectory.appendingPathComponent(name + ".jpg")
        var data = try? Data(contentsOf: file)
        if data != nil {
            // Mark as recently used, so trimming removes other images first.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        } else if let url = URL(string: urlString),
                  let downloaded = try? await URLSession.shared.data(from: url).0 {
            if let size = pixelSize(of: downloaded) {
                pixelSizes.setObject(NSValue(cgSize: size), forKey: urlString as NSString)
                if persist {
                    try? "\(Int(size.width))x\(Int(size.height))".write(to: cacheDirectory.appendingPathComponent(name + ".size"),
                                                                         atomically: true, encoding: .utf8)
                }
            }
            if persist, let small = downsample(downloaded, maxPixel: cachedPixel)?.jpegData(compressionQuality: 0.8) {
                try? small.write(to: file, options: .atomic)
                noteWrite(small.count)
            }
            data = downloaded
        }
        guard let data, let image = downsample(data, maxPixel: maxPixel) else { return nil }
        memory.setObject(image, forKey: cacheKey, cost: cost(of: image))
        return image
    }

    /// Original pixel size of an online image that remoteImage(_:) has loaded.
    static func remotePixelSize(_ urlString: String) -> CGSize? {
        if let value = pixelSizes.object(forKey: urlString as NSString) { return value.cgSizeValue }
        let file = cacheDirectory.appendingPathComponent(hash(urlString) + ".size")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let parts = text.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return CGSize(width: parts[0], height: parts[1])
    }

    private static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    // MARK: - Cache limit

    private static let writeLock = NSLock()
    private static var bytesSinceTrim: Int = 0

    /// After about 50 MB of new images, trim the cache in the background.
    private static func noteWrite(_ bytes: Int) {
        writeLock.lock()
        bytesSinceTrim += bytes
        let due = bytesSinceTrim > 50 * 1024 * 1024
        if due { bytesSinceTrim = 0 }
        writeLock.unlock()
        if due { Task.detached(priority: .utility) { trimCache() } }
    }

    /// Deletes the least recently used images until the cache is under the limit.
    static func trimCache(limit: Int64 = cacheLimit) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: keys)) ?? []
        var entries = files.compactMap { url -> (url: URL, size: Int64, date: Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > limit else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > limit {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    /// Once per cache format: removes the full-size originals older versions kept (up to many GB),
    /// plus leftover temporary files.
    static func cleanUpOldCache() {
        let key = "mediaCacheFormat"
        if UserDefaults.standard.integer(forKey: key) < 2 {
            try? FileManager.default.removeItem(at: cacheDirectory)
            URLCache.shared.removeAllCachedResponses()
            UserDefaults.standard.set(2, forKey: key)
        }
        let tmp = FileManager.default.temporaryDirectory
        let dayAgo = Date().addingTimeInterval(-86_400)
        for url in (try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if date < dayAgo { try? FileManager.default.removeItem(at: url) }
        }
        trimCache()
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

    // MARK: - Theme songs (your own audio files)

    static var themesDirectory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Themes", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func themeFileURL(named name: String) -> URL? {
        guard !name.isEmpty else { return nil }
        let url = themesDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Copies an audio file into the app and returns its file name.
    static func importTheme(from source: URL) throws -> String {
        let ext = source.pathExtension.isEmpty ? "mp3" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        try FileManager.default.copyItem(at: source, to: themesDirectory.appendingPathComponent(name))
        return name
    }

    static func deleteTheme(named name: String) {
        guard let url = themeFileURL(named: name) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes theme songs no game refers to any more.
    static func removeOrphanThemes(keeping names: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: themesDirectory.path)) ?? []
        for file in files where !names.contains(file) {
            try? FileManager.default.removeItem(at: themesDirectory.appendingPathComponent(file))
        }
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

    /// One row of "What's using space": a folder or file inside IG Arcade's own storage.
    struct SpaceItem: Identifiable {
        let id: String      // path from the app's home folder, e.g. "Library/Caches"
        let name: String
        let size: Int64
        let depth: Int
        let isFolder: Bool
    }

    /// Everything IG Arcade stores, as a tree of the biggest folders and files (read only, deletes nothing).
    /// Folders are opened while they hold a large part of the space, up to 7 levels deep.
    static func spaceBreakdown() -> [SpaceItem] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).standardizedFileURL
        let homePath = home.path.hasSuffix("/") ? home.path : home.path + "/"
        let keys: [URLResourceKey] = [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        var sizes: [String: Int64] = [:]
        var folders: Set<String> = []
        var children: [String: Set<String>] = [:]
        let maxDepth = 7

        guard let enumerator = FileManager.default.enumerator(at: home, includingPropertiesForKeys: keys,
                                                              options: [], errorHandler: { _, _ in true }) else { return [] }
        for case let url as URL in enumerator {
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(homePath) else { continue }
            let relative = String(full.dropFirst(homePath.count))
            let parts = relative.split(separator: "/").map(String.init)
            guard !parts.isEmpty else { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if parts.count <= maxDepth { folders.insert(relative) }
                // Register the folder in its parent even when empty.
                if parts.count <= maxDepth {
                    children[parts.dropLast().joined(separator: "/"), default: []].insert(relative)
                }
                continue
            }
            let size = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
            sizes["", default: 0] += size
            // Add the size to every folder above it (and to the file itself if it's shallow enough).
            for level in 1...min(parts.count, maxDepth) {
                let path = parts.prefix(level).joined(separator: "/")
                sizes[path, default: 0] += size
                children[parts.prefix(level - 1).joined(separator: "/"), default: []].insert(path)
            }
        }

        let total = max(sizes[""] ?? 0, 1)
        var rows: [SpaceItem] = []
        func add(_ parent: String, depth: Int) {
            let kids = (children[parent] ?? [])
                .map { ($0, sizes[$0] ?? 0) }
                .filter { $0.1 >= 1_000_000 }
                .sorted { $0.1 > $1.1 }
                .prefix(8)
            for (path, size) in kids {
                let isFolder = folders.contains(path)
                rows.append(SpaceItem(id: path, name: path.split(separator: "/").last.map(String.init) ?? path,
                                      size: size, depth: depth, isFolder: isFolder))
                // Open folders that hold at least 5% of everything (or 200 MB).
                if isFolder, depth + 1 < maxDepth, size * 20 >= total || size >= 200_000_000 {
                    add(path, depth: depth + 1)
                }
            }
        }
        add("", depth: 0)
        return rows
    }

    // MARK: - Files IG Arcade didn't make

    /// Folders IG Arcade itself never writes to (Documents) or only uses briefly (tmp, caches).
    /// Anything inside them may be deleted from the space list; IG Arcade's library, videos,
    /// screenshots and settings live elsewhere and can't be deleted this way.
    private static let deletableRoots = ["Documents/", "tmp/", "Library/Caches/"]

    static func canDelete(_ item: SpaceItem) -> Bool {
        deletableRoots.contains { item.id.hasPrefix($0) && item.id.count > $0.count }
    }

    static func delete(_ item: SpaceItem) {
        guard canDelete(item), !item.id.contains("..") else { return }
        let url = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(item.id)
        try? FileManager.default.removeItem(at: url)
    }

    private static var foreignFolders: [URL] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return [home.appendingPathComponent("Documents", isDirectory: true), FileManager.default.temporaryDirectory]
    }

    /// Size of Documents and tmp: files IG Arcade didn't make or doesn't need any more.
    static func foreignSize() -> Int64 {
        foreignFolders.reduce(0) { $0 + size(of: $1) }
    }

    /// Empties Documents and tmp (the folders themselves stay).
    static func deleteForeignFiles() {
        for folder in foreignFolders {
            for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Database file plus its write-ahead log and the folder with its large attachments (artwork).
    static func databaseSize(storeURL: URL?) -> Int64 {
        guard let storeURL else { return 0 }
        let folder = storeURL.deletingLastPathComponent()
        let base = storeURL.lastPathComponent
        let stem = storeURL.deletingPathExtension().lastPathComponent
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var total: Int64 = 0
        for file in files where file.hasPrefix(base) || file == ".\(stem)_SUPPORT" {
            let url = folder.appendingPathComponent(file)
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if isDirectory.boolValue {
                total += size(of: url)
            } else {
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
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
