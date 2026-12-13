import AppKit
import Foundation
import Observation
import SwiftData
import UniformTypeIdentifiers

struct ImportJob: Identifiable, Equatable {
    enum State: Equatable {
        case waiting
        case checking
        case copying
        case finished
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let source: URL
    var removeSource = false
    var state: State = .waiting
    var progress: Double = 0
    var remaining: Double?
    var note: String?

    var name: String {
        source.deletingPathExtension().lastPathComponent
    }

    var isDiscImage: Bool {
        source.pathExtension.lowercased() == "iso"
    }

    var isRunning: Bool {
        state == .checking || state == .copying
    }

    var isOpen: Bool {
        state == .waiting || isRunning
    }
}

struct TitleSet {
    let vobs: [URL]
    let size: Int64
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func cancel() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

@Observable
@MainActor
final class MediaImporter {
    static var allExtensions: Set<String> { LibraryStore.videoExtensions.union(["iso"]) }

    private(set) var jobs: [ImportJob] = []

    @ObservationIgnored private var running = false
    @ObservationIgnored private var activeJob: UUID?
    @ObservationIgnored private var cancelFlag: CancelFlag?
    @ObservationIgnored private var handledSources: Set<URL> = []

    var isActive: Bool {
        jobs.contains { $0.isOpen }
    }

    func chooseFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.title = "Videos importieren"
        panel.prompt = "Importieren"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        var types: [UTType] = [.movie, .mpeg4Movie, .quickTimeMovie]
        types += Self.allExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = types
        return panel.runModal() == .OK ? panel.urls : []
    }

    func enqueue(_ urls: [URL], library: LibraryStore, context: ModelContext, removeSource: Bool = false) {
        let accepted = urls.filter {
            Self.allExtensions.contains($0.pathExtension.lowercased()) && !(removeSource && handledSources.contains($0))
        }
        guard !accepted.isEmpty else { return }
        if removeSource {
            handledSources.formUnion(accepted)
        }
        jobs.append(contentsOf: accepted.map { ImportJob(source: $0, removeSource: removeSource) })
        guard !running else { return }
        running = true
        Task {
            await processQueue(library: library, context: context)
            running = false
        }
    }

    func cancel(_ job: ImportJob) {
        guard let current = jobs.first(where: { $0.id == job.id }) else { return }
        switch current.state {
        case .waiting:
            update(job.id) { $0.state = .cancelled }
        case .checking, .copying:
            if activeJob == job.id {
                cancelFlag?.cancel()
            }
        default:
            break
        }
    }

    func clearFinished() {
        jobs.removeAll { !$0.isOpen }
    }

    private func update(_ id: UUID, _ change: (inout ImportJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    private func processQueue(library: LibraryStore, context: ModelContext) async {
        while let job = jobs.first(where: { $0.state == .waiting }) {
            await importFile(job, library: library)
            await library.scan(context: context)
        }
    }

    private func importFile(_ job: ImportJob, library: LibraryStore) async {
        let flag = CancelFlag()
        cancelFlag = flag
        activeJob = job.id
        defer {
            cancelFlag = nil
            activeJob = nil
        }

        let ext = job.source.pathExtension.lowercased()
        if ext == "iso" {
            await importDisc(job, library: library, flag: flag)
            return
        }

        update(job.id) {
            $0.state = .copying
            $0.progress = 0
            $0.remaining = nil
        }

        let parsed = LibraryStore.parse(job.name)
        let target = Self.uniqueURL(
            in: library.folder,
            base: Self.fileBaseName(title: parsed.title, year: parsed.year),
            ext: ext
        )
        let temporary = library.folder.appendingPathComponent(".import-\(job.id.uuidString).\(ext)")
        let source = job.source
        let jobID = job.id
        let startedAt = Date()

        let result = await Task.detached(priority: .userInitiated) { () -> Bool in
            Self.copyFile(from: source, to: temporary, cancel: flag) { fraction in
                Task { @MainActor [weak self] in
                    self?.reportCopy(fraction, jobID: jobID, startedAt: startedAt)
                }
            }
        }.value

        if flag.isCancelled {
            try? FileManager.default.removeItem(at: temporary)
            update(job.id) { $0.state = .cancelled }
            return
        }
        guard result, (try? FileManager.default.moveItem(at: temporary, to: target)) != nil else {
            try? FileManager.default.removeItem(at: temporary)
            update(job.id) { $0.state = .failed("Die Datei konnte nicht kopiert werden.") }
            return
        }
        update(job.id) {
            $0.progress = 1
            $0.remaining = nil
            $0.state = .finished
        }
    }

    private func importDisc(_ job: ImportJob, library: LibraryStore, flag: CancelFlag) async {
        update(job.id) { $0.state = .checking }
        guard let ffmpeg = MediaProbe.ffmpegURL else {
            update(job.id) { $0.state = .failed("ffmpeg fehlt in der App.") }
            return
        }

        let attachment = await Self.attachImage(job.source)
        guard let mounts = attachment.mountPoints, !mounts.isEmpty else {
            let detail = attachment.error.map { " (\($0))" } ?? ""
            update(job.id) { $0.state = .failed("Die ISO-Datei konnte nicht geöffnet werden\(detail).") }
            return
        }

        let analysis = await Task.detached(priority: .userInitiated) { () -> (URL, [DVDTitle], Bool)? in
            guard let videoTS = mounts.compactMap({ DVDStructure.videoTSFolder(in: $0) }).first else { return nil }
            let chosen = DVDStructure.selectTitles(DVDStructure.titles(in: videoTS))
            let protected = Set(chosen.map { $0.vtsNumber }).contains { vts in
                DVDStructure.titleVOBs(in: videoTS, vts: vts).first.map { Self.isScrambled($0) } ?? false
            }
            return (videoTS, chosen, protected)
        }.value

        var failure: String?
        var saved = 0
        var problems: [String] = []

        if let analysis {
            let (videoTS, titles, protected) = analysis
            if titles.isEmpty {
                failure = "Auf der DVD wurde kein Film gefunden."
            } else if protected {
                failure = "Diese DVD ist kopiergeschützt und kann nicht importiert werden."
            } else {
                update(job.id) {
                    $0.state = .copying
                    $0.progress = 0
                    $0.remaining = nil
                }
                let parsed = LibraryStore.parse(job.name)
                let totalSectors = Double(max(titles.reduce(UInt64(0)) { $0 + $1.sectorCount }, 1))
                var done: Double = 0
                let startedAt = Date()
                let jobID = job.id

                for (index, title) in titles.enumerated() {
                    let scale = Double(title.sectorCount) / totalSectors
                    let base = done
                    let temporary = library.folder.appendingPathComponent(".import-\(job.id.uuidString)-\(index).mkv")
                    let result = await Task.detached(priority: .userInitiated) {
                        DVDStructure.extract(title, videoTS: videoTS, ffmpeg: ffmpeg, output: temporary, cancel: flag) { fraction in
                            Task { @MainActor [weak self] in
                                self?.reportCopy(base + fraction * scale, jobID: jobID, startedAt: startedAt)
                            }
                        }
                    }.value
                    done += scale

                    if flag.isCancelled {
                        try? FileManager.default.removeItem(at: temporary)
                        break
                    }
                    guard result.success else {
                        try? FileManager.default.removeItem(at: temporary)
                        problems.append("Titel \(index + 1): \(result.error ?? "fehlgeschlagen")")
                        continue
                    }
                    let name = titles.count > 1 ? "\(parsed.title) \(index + 1)" : parsed.title
                    let target = Self.uniqueURL(in: library.folder, base: Self.fileBaseName(title: name, year: parsed.year), ext: "mkv")
                    if (try? FileManager.default.moveItem(at: temporary, to: target)) != nil {
                        saved += 1
                    } else {
                        try? FileManager.default.removeItem(at: temporary)
                        problems.append("Titel \(index + 1): konnte nicht gespeichert werden")
                    }
                }
                if saved == 0 && !flag.isCancelled {
                    failure = problems.isEmpty ? "Der Film konnte nicht übernommen werden." : problems.joined(separator: " · ")
                }
            }
        } else {
            failure = "In der ISO wurde keine Video-DVD gefunden."
        }

        await Self.detach(attachment.devices, mountPoints: mounts)

        if flag.isCancelled {
            update(job.id) { $0.state = .cancelled }
            return
        }
        if let failure {
            update(job.id) { $0.state = .failed(failure) }
            return
        }
        update(job.id) {
            $0.progress = 1
            $0.remaining = nil
            $0.state = .finished
            if !problems.isEmpty {
                $0.note = "Übersprungen: " + problems.joined(separator: " · ")
            }
        }
        if job.removeSource {
            try? FileManager.default.trashItem(at: job.source, resultingItemURL: nil)
        }
    }

    private func reportCopy(_ fraction: Double, jobID: UUID, startedAt: Date) {
        var remaining: Double?
        if fraction > 0.02 {
            let elapsed = Date().timeIntervalSince(startedAt)
            remaining = elapsed * (1 - fraction) / fraction
        }
        update(jobID) {
            guard $0.state == .copying else { return }
            $0.progress = fraction
            $0.remaining = remaining
        }
    }

    nonisolated static func checkDiscImage(_ url: URL) async -> String? {
        let attachment = await attachImage(url)
        guard let mounts = attachment.mountPoints, !mounts.isEmpty else {
            let detail = attachment.error.map { " (\($0))" } ?? ""
            return "Die ISO-Datei konnte nicht geöffnet werden\(detail)."
        }
        let titles = mounts.flatMap { titleSets(in: $0) }
        var problem: String?
        if let main = titles.max(by: { $0.size < $1.size }) {
            if isScrambled(main.vobs[0]) {
                problem = "Diese ISO ist kopiergeschützt und kann nicht abgespielt werden."
            }
        } else {
            problem = "In der ISO wurde keine Video-DVD gefunden."
        }
        await detach(attachment.devices, mountPoints: mounts)
        return problem
    }

    nonisolated static func copyFile(from source: URL, to target: URL, cancel: CancelFlag, progress: @escaping @Sendable (Double) -> Void) -> Bool {
        let size = Int64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard FileManager.default.createFile(atPath: target.path, contents: nil),
              let input = try? FileHandle(forReadingFrom: source),
              let output = try? FileHandle(forWritingTo: target)
        else { return false }
        defer {
            try? input.close()
            try? output.close()
        }
        var copied: Int64 = 0
        var lastReport = Date.distantPast
        while !cancel.isCancelled {
            let chunk: Data
            do {
                guard let data = try input.read(upToCount: 8 << 20), !data.isEmpty else { return true }
                chunk = data
                try output.write(contentsOf: chunk)
            } catch {
                return false
            }
            copied += Int64(chunk.count)
            if size > 0, Date().timeIntervalSince(lastReport) > 0.25 {
                lastReport = .now
                progress(min(Double(copied) / Double(size), 1))
            }
        }
        return false
    }

    nonisolated static func attachImage(_ url: URL) async -> (mountPoints: [URL]?, devices: [String], error: String?) {
        let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")
        let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
        let attempts: [(URL, [String])] = [
            (diskutil, ["image", "--plist", "attach", "--readOnly", "--mountOptions", "nobrowse", url.path]),
            (diskutil, ["image", "attach", "--plist", "--readOnly", "--mountOptions", "nobrowse", url.path]),
            (hdiutil, ["attach", url.path, "-readonly", "-nobrowse", "-noverify", "-noautoopen", "-plist"]),
            (hdiutil, ["attach", url.path, "-readonly", "-nobrowse", "-noverify", "-noautoopen", "-plist", "-imagekey", "diskimage-class=CRawDiskImage"])
        ]
        var lastError: String?
        for (tool, arguments) in attempts {
            let result = await runCapturing(tool, arguments)
            if result.status == 0,
               let plist = parsePlist(result.output),
               let entities = plist["system-entities"] as? [[String: Any]] {
                let mounts = entities
                    .compactMap { $0["mount-point"] as? String }
                    .map { URL(fileURLWithPath: $0, isDirectory: true) }
                let devices = entities.compactMap { $0["dev-entry"] as? String }
                if !mounts.isEmpty {
                    return (mounts, devices, nil)
                }
                await detach(devices, mountPoints: [])
                lastError = "kein lesbares Dateisystem"
            } else if let message = meaningfulLine(result.error) ?? meaningfulLine(result.output) {
                lastError = message
            }
        }
        return (nil, [], lastError)
    }

    nonisolated static func parsePlist(_ data: Data) -> [String: Any]? {
        if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            return plist
        }
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>", range: start.upperBound..<text.endIndex)
        else { return nil }
        let xml = Data(text[start.lowerBound..<end.upperBound].utf8)
        return try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any]
    }

    nonisolated static func meaningfulLine(_ data: Data) -> String? {
        String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.uppercased().hasPrefix("WARNING") && !$0.localizedCaseInsensitiveContains("deprecated") && !$0.hasPrefix("<") }
            .last
    }

    nonisolated static func detach(_ devices: [String], mountPoints: [URL]) async {
        let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")
        let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
        if let device = devices.sorted(by: { $0.count < $1.count }).first {
            if await runTool(diskutil, ["eject", device]) { return }
            if await runTool(hdiutil, ["detach", device, "-force"]) { return }
        }
        for mount in mountPoints {
            if await runTool(diskutil, ["unmount", "force", mount.path]) { continue }
            _ = await runTool(hdiutil, ["detach", mount.path, "-force"])
        }
    }

    nonisolated static func runCapturing(_ tool: URL, _ arguments: [String]) async -> (status: Int32, output: Data, error: Data) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(status: Int32, output: Data, error: Data), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = tool
                process.arguments = arguments
                let outputPipe = Pipe()
                let errorPipe = Pipe()
                process.standardOutput = outputPipe
                process.standardError = errorPipe
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: (-1, Data(), Data(error.localizedDescription.utf8)))
                    return
                }
                let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let errorOutput = errorPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, output, errorOutput))
            }
        }
    }

    nonisolated static func runTool(_ tool: URL, _ arguments: [String]) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let process = Process()
            process.executableURL = tool
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus == 0)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: false)
            }
        }
    }

    nonisolated static func titleSets(in mount: URL) -> [TitleSet] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil),
              let videoTS = entries.first(where: { $0.lastPathComponent.uppercased() == "VIDEO_TS" }),
              let files = try? fileManager.contentsOfDirectory(at: videoTS, includingPropertiesForKeys: [.fileSizeKey])
        else { return [] }

        var groups: [String: [(url: URL, size: Int64)]] = [:]
        for file in files {
            let name = file.lastPathComponent.uppercased()
            guard name.hasPrefix("VTS_"), name.hasSuffix(".VOB"), !name.hasSuffix("_0.VOB") else { continue }
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            groups[String(name.prefix(6)), default: []].append((url: file, size: size))
        }

        let sets = groups.keys.sorted().compactMap { key -> TitleSet? in
            guard let parts = groups[key] else { return nil }
            let sorted = parts.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
            return TitleSet(vobs: sorted.map { $0.url }, size: sorted.reduce(Int64(0)) { $0 + $1.size })
        }
        let relevant = sets.filter { $0.size >= 50_000_000 }
        if !relevant.isEmpty { return relevant }
        if let largest = sets.max(by: { $0.size < $1.size }) { return [largest] }
        return []
    }

    nonisolated static func isScrambled(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let sectorSize: UInt64 = 2048
        guard let end = try? handle.seekToEnd(), end >= sectorSize else { return false }
        let sectors = end / sectorSize
        let samples: UInt64 = 400
        var scrambled = 0
        var checked = 0
        for index in 0..<samples {
            let sector = (sectors * index) / samples
            guard (try? handle.seek(toOffset: sector * sectorSize)) != nil,
                  let data = try? handle.read(upToCount: Int(sectorSize)),
                  data.count == Int(sectorSize) else { continue }
            let bytes = [UInt8](data)
            guard bytes[0] == 0, bytes[1] == 0, bytes[2] == 1, bytes[3] == 0xBA else { continue }
            checked += 1
            if bytes[0x14] & 0x30 != 0 {
                scrambled += 1
            }
        }
        return checked > 0 && scrambled > 0
    }

    nonisolated static func capture(_ tool: URL, _ arguments: [String]) async -> String {
        await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = tool
                process.arguments = arguments
                let pipe = Pipe()
                process.standardError = pipe
                process.standardOutput = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: "")
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: String(decoding: data, as: UTF8.self))
            }
        }
    }

    nonisolated static func parseDuration(_ text: String) -> Double? {
        guard let match = text.firstMatch(of: #/Duration: (\d+):(\d+):(\d+(?:\.\d+)?)/#) else { return nil }
        let hours = Double(match.1) ?? 0
        let minutes = Double(match.2) ?? 0
        let seconds = Double(match.3) ?? 0
        let total = hours * 3600 + minutes * 60 + seconds
        return total > 0 ? total : nil
    }

    nonisolated static func fileBaseName(title: String, year: Int?) -> String {
        let safe = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        let base = safe.isEmpty ? "Film" : safe
        if let year { return "\(base) (\(year))" }
        return base
    }

    nonisolated static func uniqueURL(in folder: URL, base: String, ext: String) -> URL {
        var candidate = folder.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }
}
