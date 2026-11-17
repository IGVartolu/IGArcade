import Foundation
import Compression
import UIKit

/// What IG Arcade reads from an .ipa file.
struct IPAInfo {
    let bundleID: String
    let name: String?
    let version: String?
    /// PNG data of the app icon, when the IPA contains one.
    let icon: Data?
}

/// Reads the app ID, name and icon from an .ipa (a zip file) without unpacking it.
/// Only the zip directory and the few small files needed are read, so multi-GB games are fine.
enum IPAReader {
    enum ReadError: LocalizedError {
        case notZip, noApp, unsupported, corrupt

        var errorDescription: String? {
            switch self {
            case .notZip: return "That file isn't an IPA."
            case .noApp: return "No app was found inside that IPA."
            case .unsupported: return "This IPA uses a format IG Arcade can't read."
            case .corrupt: return "The IPA looks damaged."
            }
        }
    }

    private struct Entry {
        let name: String
        let method: UInt16
        let compressedSize: UInt64
        let size: UInt64
        let localOffset: UInt64
    }

    static func read(url: URL) throws -> IPAInfo {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let entries = try centralDirectory(handle)
        guard let plistEntry = entries.first(where: { isMainInfoPlist($0.name) }) else { throw ReadError.noApp }
        let plistData = try extract(plistEntry, from: handle)
        guard let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let bundleID = plist["CFBundleIdentifier"] as? String else { throw ReadError.corrupt }

        let name = (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String)
        let version = plist["CFBundleShortVersionString"] as? String
        let appFolder = String(plistEntry.name.dropLast("Info.plist".count))
        let icon = try? iconData(plist: plist, appFolder: appFolder, entries: entries, handle: handle)
        return IPAInfo(bundleID: bundleID, name: name, version: version, icon: icon)
    }

    // MARK: - Zip structure

    private static func isMainInfoPlist(_ name: String) -> Bool {
        let parts = name.split(separator: "/")
        return parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
    }

    private static func centralDirectory(_ handle: FileHandle) throws -> [Entry] {
        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else { throw ReadError.notZip }
        let tailLength = min(fileSize, 65_557)
        let tail = try read(handle, at: fileSize - tailLength, count: Int(tailLength))

        var eocd = -1
        var index = tail.count - 22
        while index >= 0 {
            if tail.u32(index) == 0x0605_4b50 { eocd = index; break }
            index -= 1
        }
        guard eocd >= 0 else { throw ReadError.notZip }

        var directorySize = UInt64(tail.u32(eocd + 12))
        var directoryOffset = UInt64(tail.u32(eocd + 16))
        if directoryOffset == 0xFFFF_FFFF || directorySize == 0xFFFF_FFFF {
            // ZIP64: large IPAs keep the real values in a separate record.
            let locator = eocd - 20
            guard locator >= 0, tail.u32(locator) == 0x0706_4b50 else { throw ReadError.unsupported }
            let record = try read(handle, at: tail.u64(locator + 8), count: 56)
            guard record.u32(0) == 0x0606_4b50 else { throw ReadError.corrupt }
            directorySize = record.u64(40)
            directoryOffset = record.u64(48)
        }
        guard directorySize < 300_000_000 else { throw ReadError.unsupported }
        let directory = try read(handle, at: directoryOffset, count: Int(directorySize))

        var entries: [Entry] = []
        var p = 0
        while p + 46 <= directory.count, directory.u32(p) == 0x0201_4b50 {
            let method = directory.u16(p + 10)
            var compressedSize = UInt64(directory.u32(p + 20))
            var size = UInt64(directory.u32(p + 24))
            let nameLength = Int(directory.u16(p + 28))
            let extraLength = Int(directory.u16(p + 30))
            let commentLength = Int(directory.u16(p + 32))
            var localOffset = UInt64(directory.u32(p + 42))
            guard p + 46 + nameLength + extraLength <= directory.count else { break }

            let nameStart = directory.startIndex + p + 46
            let nameData = directory.subdata(in: nameStart..<(nameStart + nameLength))
            let name = String(decoding: nameData, as: UTF8.self)

            var e = p + 46 + nameLength
            let extraEnd = e + extraLength
            while e + 4 <= extraEnd {
                let id = directory.u16(e)
                let length = Int(directory.u16(e + 2))
                if id == 0x0001 {
                    var q = e + 4
                    if size == 0xFFFF_FFFF, q + 8 <= extraEnd { size = directory.u64(q); q += 8 }
                    if compressedSize == 0xFFFF_FFFF, q + 8 <= extraEnd { compressedSize = directory.u64(q); q += 8 }
                    if localOffset == 0xFFFF_FFFF, q + 8 <= extraEnd { localOffset = directory.u64(q) }
                }
                e += 4 + length
            }

            entries.append(Entry(name: name, method: method, compressedSize: compressedSize, size: size, localOffset: localOffset))
            p += 46 + nameLength + extraLength + commentLength
        }
        guard !entries.isEmpty else { throw ReadError.corrupt }
        return entries
    }

    private static func extract(_ entry: Entry, from handle: FileHandle) throws -> Data {
        guard entry.size > 0, entry.size < 60_000_000, entry.compressedSize < 60_000_000 else { throw ReadError.unsupported }
        let header = try read(handle, at: entry.localOffset, count: 30)
        guard header.u32(0) == 0x0403_4b50 else { throw ReadError.corrupt }
        let start = entry.localOffset + 30 + UInt64(header.u16(26)) + UInt64(header.u16(28))
        let raw = try read(handle, at: start, count: Int(entry.compressedSize))
        switch entry.method {
        case 0: return raw
        case 8: return try inflate(raw, size: Int(entry.size))
        default: throw ReadError.unsupported
        }
    }

    /// Zip uses raw DEFLATE, which is what COMPRESSION_ZLIB decodes.
    private static func inflate(_ data: Data, size: Int) throws -> Data {
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { destination -> Int in
            data.withUnsafeBytes { source -> Int in
                guard let dst = destination.bindMemory(to: UInt8.self).baseAddress,
                      let src = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dst, size, src, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ReadError.corrupt }
        return output
    }

    private static func read(_ handle: FileHandle, at offset: UInt64, count: Int) throws -> Data {
        try handle.seek(toOffset: offset)
        guard let data = try handle.read(upToCount: count), data.count == count else { throw ReadError.corrupt }
        return data
    }

    // MARK: - Icon

    private static func iconData(plist: [String: Any], appFolder: String, entries: [Entry], handle: FileHandle) throws -> Data? {
        var names: [String] = []
        for key in ["CFBundleIcons~ipad", "CFBundleIcons"] {
            if let icons = plist[key] as? [String: Any],
               let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
               let files = primary["CFBundleIconFiles"] as? [String] {
                names += files
            }
        }
        if let files = plist["CFBundleIconFiles"] as? [String] { names += files }
        if let file = plist["CFBundleIconFile"] as? String { names.append(file) }
        names.append("AppIcon")
        let prefixes = names.map { ($0 as NSString).deletingPathExtension.lowercased() }

        let candidates = entries.filter { entry in
            guard entry.name.hasPrefix(appFolder) else { return false }
            let file = String(entry.name.dropFirst(appFolder.count)).lowercased()
            return !file.contains("/") && file.hasSuffix(".png") && prefixes.contains { file.hasPrefix($0) }
        }
        guard let best = candidates.max(by: { $0.size < $1.size }) else { return nil }
        // UIImage understands Apple's optimized PNGs; re-encode to a normal PNG.
        guard let image = UIImage(data: try extract(best, from: handle)) else { return nil }
        return image.pngData()
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        let i = startIndex + offset
        return UInt16(self[i]) | UInt16(self[i + 1]) << 8
    }

    func u32(_ offset: Int) -> UInt32 {
        UInt32(u16(offset)) | UInt32(u16(offset + 2)) << 16
    }

    func u64(_ offset: Int) -> UInt64 {
        UInt64(u32(offset)) | UInt64(u32(offset + 4)) << 32
    }
}
