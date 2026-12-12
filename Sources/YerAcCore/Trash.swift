import Foundation
import Darwin

public struct TrashItem: Identifiable {
    public let name: String
    public let bytes: Int64
    public let fileCount: Int
    public var id: String { name }
    fileprivate let nodes: [String: TrashIdentity]
}

private struct TrashIdentity: Equatable {
    let device: Int32, inode: UInt64, mode: UInt16, size: Int64
    let modified: timespec, changed: timespec
    init(_ s: stat) {
        device = s.st_dev; inode = s.st_ino; mode = s.st_mode; size = s.st_size
        modified = s.st_mtimespec; changed = s.st_ctimespec
    }
    static func == (a: Self, b: Self) -> Bool {
        a.sameObject(b) && a.mode == b.mode && a.size == b.size &&
        a.modified.tv_sec == b.modified.tv_sec && a.modified.tv_nsec == b.modified.tv_nsec &&
        a.changed.tv_sec == b.changed.tv_sec && a.changed.tv_nsec == b.changed.tv_nsec
    }
    func sameObject(_ b: Self) -> Bool { device == b.device && inode == b.inode }
    var directory: Bool { mode & UInt16(S_IFMT) == UInt16(S_IFDIR) }
}

public struct TrashSnapshot {
    public let items: [TrashItem]
    fileprivate let root: TrashIdentity
}

public enum TrashError: LocalizedError {
    case inaccessible, unsafe, changed, limit, cancelled
    public var errorDescription: String? {
        switch self {
        case .inaccessible: return L("Çöp Kutusu okunamadı. macOS izinlerini kontrol et; gerekirse Yer Aç için Tam Disk Erişimi verip uygulamayı yeniden aç.")
        case .unsafe: return L("Çöp yolu doğrulanamadı; hiçbir dış klasöre erişilmedi.")
        case .changed: return L("Çöp öğesi taramadan sonra değişti. Yeniden tara.")
        case .limit: return L("Çöp öğesi güvenli tarama sınırını aştı; Finder’dan incele.")
        case .cancelled: return L("Çöp temizliği durduruldu. Kalan öğeler korundu.")
        }
    }
}

/// An independent deletion scope: only immediate entries of this user's .Trash.
/// Descriptors anchor every recursive step. Symlinks are unlinked, never followed.
public final class TrashManager {
    private let home: URL
    private let exclusions:Exclusions
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, excluded:[URL]=[]) { self.home = home.standardizedFileURL;self.exclusions=Exclusions(excluded) }
    public var root: URL { home.appendingPathComponent(".Trash") }

    private func openRoot() throws -> (Int32, TrashIdentity) {
        guard home.path == home.resolvingSymlinksInPath().path,
              root.path == root.resolvingSymlinksInPath().path else { throw TrashError.unsafe }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw TrashError.inaccessible }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_uid == geteuid() else { close(fd); throw TrashError.unsafe }
        return (fd, TrashIdentity(s))
    }
    private func names(_ fd: Int32) throws -> [String] {
        // openat(.) gets a fresh directory offset, unlike dup().
        let copy = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard copy >= 0, let directory = fdopendir(copy) else { if copy >= 0 { close(copy) }; throw TrashError.inaccessible }
        defer { closedir(directory) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(validatingUTF8: $0) }
            }
            guard let name else { throw TrashError.unsafe }
            if name == "." || name == ".." { continue }
            guard !name.contains("/"), !name.contains("\0") else { throw TrashError.unsafe }
            names.append(name)
            if names.count > 100_000 { throw TrashError.limit }
        }
        guard errno == 0 else { throw TrashError.inaccessible }
        return names.sorted()
    }
    private func inspect(_ name: String, parent: Int32, relative: String, depth: Int,
                         nodes: inout [String: TrashIdentity], bytes: inout Int64, files: inout Int,
                         cancellation: Cancellation) throws {
        guard !cancellation.isCancelled else { throw TrashError.cancelled }
        guard depth < 64, nodes.count < 100_000 else { throw TrashError.limit }
        var s = stat()
        guard fstatat(parent, name, &s, AT_SYMLINK_NOFOLLOW) == 0 else { throw TrashError.changed }
        let identity = TrashIdentity(s)
        var parentStat = stat()
        guard fstat(parent, &parentStat) == 0, s.st_dev == parentStat.st_dev,
              s.st_uid == geteuid(), [S_IFDIR, S_IFREG, S_IFLNK].contains(s.st_mode & UInt16(S_IFMT)) else { throw TrashError.unsafe }
        nodes[relative] = identity
        bytes += Int64(s.st_blocks) * 512
        if identity.directory {
            let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw TrashError.changed }; defer { close(fd) }
            var actual = stat()
            guard fstat(fd, &actual) == 0, TrashIdentity(actual) == identity else { throw TrashError.changed }
            for child in try names(fd) { try inspect(child, parent: fd, relative: relative + "/" + child, depth: depth + 1, nodes: &nodes, bytes: &bytes, files: &files, cancellation: cancellation) }
            guard fstat(fd, &actual) == 0, TrashIdentity(actual) == identity else { throw TrashError.changed }
        } else { files += 1 }
    }
    public func scan(cancellation: Cancellation = Cancellation()) throws -> TrashSnapshot {
        let (fd, identity) = try openRoot(); defer { close(fd) }
        var items: [TrashItem] = []
        for name in try names(fd) {
            if exclusions.blocksTree(home.appendingPathComponent(".Trash").appendingPathComponent(name)){continue}
            var nodes: [String: TrashIdentity] = [:], bytes: Int64 = 0, files = 0
            try inspect(name, parent: fd, relative: name, depth: 0, nodes: &nodes, bytes: &bytes, files: &files, cancellation: cancellation)
            items.append(TrashItem(name: name, bytes: bytes, fileCount: files, nodes: nodes))
        }
        return TrashSnapshot(items: items.sorted { $0.bytes > $1.bytes }, root: identity)
    }
    public func clean(_ snapshot: TrashSnapshot, selected: Set<String>, cancellation: Cancellation = Cancellation()) -> CleanupRecord {
        var record = CleanupRecord()
        let items = snapshot.items.filter { selected.contains($0.id) }
        record.requestedBytes = items.reduce(0) { $0 + $1.bytes }
        let before = DiskReading.current(path: home.path)?.available
        do {
            let (fd, identity) = try openRoot(); defer { close(fd) }
            guard identity.sameObject(snapshot.root) else { throw TrashError.changed }
            for item in items {
                if exclusions.blocksTree(home.appendingPathComponent(".Trash").appendingPathComponent(item.name)){record.skipped.append(item.name);continue}
                if cancellation.isCancelled { record.skipped.append(TrashError.cancelled.localizedDescription); break }
                do {
                    // A complete fresh manifest must match before any part is removed.
                    var fresh: [String: TrashIdentity] = [:], bytes: Int64 = 0, files = 0
                    try inspect(item.name, parent: fd, relative: item.name, depth: 0, nodes: &fresh, bytes: &bytes, files: &files, cancellation: cancellation)
                    guard fresh == item.nodes else { throw TrashError.changed }
                    var children: [String: [String]] = [:]
                    for path in fresh.keys { children[(path as NSString).deletingLastPathComponent, default: []].append((path as NSString).lastPathComponent) }
                    children = children.mapValues { $0.sorted() }
                    try remove(item.name, parent: fd, relative: item.name, expected: fresh, children: children, anchor: fd, rootIdentity: identity, cancellation: cancellation)
                    record.removed.append(L("Çöp Kutusu: %@", item.name))
                } catch { record.errors.append("\(item.name): \(error.localizedDescription)") }
            }
        } catch { record.errors.append(error.localizedDescription) }
        if let before, let after = DiskReading.current(path: home.path)?.available { record.freedBytes = max(0, after - before) }
        return record
    }
    private func reachable(_ relative: String, anchor: Int32, rootIdentity: TrashIdentity, expected: [String: TrashIdentity]) throws {
        let (current, identity) = try openRoot(); defer { close(current) }
        guard identity.sameObject(rootIdentity) else { throw TrashError.changed }
        var fd = dup(anchor)
        guard fd >= 0 else { throw TrashError.changed }; defer { close(fd) }
        let parts = relative.split(separator: "/").map(String.init)
        var path = ""
        for (index, part) in parts.enumerated() {
            path = path.isEmpty ? part : path + "/" + part
            var s = stat()
            guard let original = expected[path], fstatat(fd, part, &s, AT_SYMLINK_NOFOLLOW) == 0,
                  TrashIdentity(s).sameObject(original) else { throw TrashError.changed }
            if index < parts.count - 1 {
                guard original.directory else { throw TrashError.changed }
                let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard next >= 0 else { throw TrashError.changed }
                close(fd); fd = next
            }
        }
    }
    private func remove(_ name: String, parent: Int32, relative: String, expected: [String: TrashIdentity], children expectedChildren: [String: [String]], anchor: Int32, rootIdentity: TrashIdentity, cancellation: Cancellation) throws {
        guard !cancellation.isCancelled else { throw TrashError.cancelled }
        try reachable(relative, anchor: anchor, rootIdentity: rootIdentity, expected: expected)
        var s = stat()
        guard let original = expected[relative], fstatat(parent, name, &s, AT_SYMLINK_NOFOLLOW) == 0,
              TrashIdentity(s) == original else { throw TrashError.changed }
        if original.directory {
            let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw TrashError.changed }; defer { close(fd) }
            guard fstat(fd, &s) == 0, TrashIdentity(s) == original else { throw TrashError.changed }
            let children = try names(fd)
            guard children == expectedChildren[relative, default: []] else { throw TrashError.changed }
            for child in children { try remove(child, parent: fd, relative: relative + "/" + child, expected: expected, children: expectedChildren, anchor: anchor, rootIdentity: rootIdentity, cancellation: cancellation) }
            guard !cancellation.isCancelled else { throw TrashError.cancelled }
            try reachable(relative, anchor: anchor, rootIdentity: rootIdentity, expected: expected)
            guard fstatat(parent, name, &s, AT_SYMLINK_NOFOLLOW) == 0, TrashIdentity(s).sameObject(original),
                  unlinkat(parent, name, AT_REMOVEDIR) == 0 else { throw TrashError.changed }
        } else {
            try reachable(relative, anchor: anchor, rootIdentity: rootIdentity, expected: expected)
            guard unlinkat(parent, name, 0) == 0 else { throw TrashError.changed }
        }
    }
}
