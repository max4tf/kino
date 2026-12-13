import AppKit
import Foundation
import Observation
import SwiftData
import UniformTypeIdentifiers

struct ImportJob: Identifiable, Equatable {
    enum State: Equatable {
        case waiting
        case copying
        case converting
        case finished
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let source: URL
    var state: State = .waiting
    var progress: Double = 0
    var remaining: Double?
    var note: String?

    var name: String {
        source.deletingPathExtension().lastPathComponent
    }

    var isRunning: Bool {
        state == .copying || state == .converting
    }

    var isOpen: Bool {
        state == .waiting || isRunning
    }
}

final class LogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        if data.count > 16_384 {
            data = Data(data.suffix(16_384))
        }
        lock.unlock()
    }

    var contents: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

struct TitleSet {
    let vobs: [URL]
    let size: Int64
}

struct ProgressScale {
    let duration: Double?
    let base: Double
    let scale: Double
}

@Observable
@MainActor
final class MediaImporter {
    static let directExtensions: Set<String> = ["mp4", "m4v", "mov"]
    static let convertExtensions: Set<String> = ["mkv", "avi", "webm", "m2ts", "mts", "ts", "mpg", "mpeg", "vob", "wmv", "flv"]
    static let discImageExtensions: Set<String> = ["iso"]
    static var allExtensions: Set<String> { directExtensions.union(convertExtensions).union(discImageExtensions) }

    private(set) var jobs: [ImportJob] = []
    let ffmpegURL: URL?

    @ObservationIgnored private var running = false
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var cancelledJob: UUID?
    @ObservationIgnored private var jobStartedAt: Date?

    init() {
        var candidates: [URL] = []
        #if arch(arm64)
        if let bundled = Bundle.main.url(forResource: "ffmpeg", withExtension: nil) {
            candidates.append(bundled)
        }
        #endif
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/ffmpeg"))
        ffmpegURL = candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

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

    func enqueue(_ urls: [URL], library: LibraryStore, context: ModelContext) {
        let accepted = urls.filter { Self.allExtensions.contains($0.pathExtension.lowercased()) }
        guard !accepted.isEmpty else { return }
        jobs.append(contentsOf: accepted.map { ImportJob(source: $0) })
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
        case .copying, .converting:
            cancelledJob = job.id
            process?.terminate()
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
            let ext = job.source.pathExtension.lowercased()
            if Self.directExtensions.contains(ext) {
                await copy(job, library: library)
            } else if Self.discImageExtensions.contains(ext) {
                await importDiscImage(job, library: library)
            } else {
                await convert(job, library: library)
            }
            await library.scan(context: context)
        }
    }

    private func copy(_ job: ImportJob, library: LibraryStore) async {
        update(job.id) { $0.state = .copying }
        let parsed = LibraryStore.parse(job.name)
        let target = Self.uniqueURL(
            in: library.folder,
            base: Self.fileBaseName(title: parsed.title, year: parsed.year),
            ext: job.source.pathExtension.lowercased()
        )
        let source = job.source
        let success = await Task.detached(priority: .userInitiated) {
            (try? FileManager.default.copyItem(at: source, to: target)) != nil
        }.value
        update(job.id) {
            $0.progress = 1
            $0.state = success ? .finished : .failed("Die Datei konnte nicht kopiert werden.")
        }
    }

    private func convert(_ job: ImportJob, library: LibraryStore) async {
        guard let ffmpegURL else {
            update(job.id) { $0.state = .failed("ffmpeg fehlt. Installier es mit „brew install ffmpeg“.") }
            return
        }
        begin(job)

        let temporary = library.folder.appendingPathComponent(".import-\(job.id.uuidString).mp4")
        let result = await transcode(input: job.source.path, jobID: job.id, ffmpeg: ffmpegURL, output: temporary, base: 0, scale: 1)
        process = nil

        if finishIfCancelled(job, temporaries: [temporary]) { return }
        guard result.success else {
            try? FileManager.default.removeItem(at: temporary)
            let detail = result.error.map { " (\($0))" } ?? ""
            update(job.id) { $0.state = .failed("Die Datei konnte nicht umgewandelt werden\(detail).") }
            return
        }

        let parsed = LibraryStore.parse(job.name)
        let target = Self.uniqueURL(in: library.folder, base: Self.fileBaseName(title: parsed.title, year: parsed.year), ext: "mp4")
        if (try? FileManager.default.moveItem(at: temporary, to: target)) != nil {
            complete(job)
        } else {
            try? FileManager.default.removeItem(at: temporary)
            update(job.id) { $0.state = .failed("Die Datei konnte nicht gespeichert werden.") }
        }
    }

    private func importDiscImage(_ job: ImportJob, library: LibraryStore) async {
        guard let ffmpegURL else {
            update(job.id) { $0.state = .failed("ffmpeg fehlt. Installier es mit „brew install ffmpeg“.") }
            return
        }
        begin(job)

        let attachment = await Self.attachImage(job.source)
        guard let mountPoints = attachment.mountPoints, !mountPoints.isEmpty else {
            let detail = attachment.error.map { " (\($0))" } ?? ""
            update(job.id) { $0.state = .failed("Die ISO-Datei konnte nicht geöffnet werden\(detail).") }
            return
        }

        var failure: String? = "In der ISO wurde keine Video-DVD gefunden."
        for mount in mountPoints {
            let hasVideo = await Task.detached { !Self.titleSets(in: mount).isEmpty }.value
            guard hasVideo else { continue }
            failure = await convertTitles(of: job, mountedAt: mount, ffmpeg: ffmpegURL, library: library)
            break
        }

        await Self.detach(attachment.devices, mountPoints: mountPoints)

        if let failure {
            update(job.id) { $0.state = .failed(failure) }
        }
    }

    private func convertTitles(of job: ImportJob, mountedAt mount: URL, ffmpeg: URL, library: LibraryStore) async -> String? {
        let titles = await Task.detached(priority: .userInitiated) {
            Self.titleSets(in: mount)
        }.value
        guard !titles.isEmpty else {
            return "In der ISO wurde keine Video-DVD gefunden."
        }

        let firstParts = titles.map { $0.vobs[0] }
        let scrambled = await Task.detached(priority: .userInitiated) {
            firstParts.map { Self.isScrambled($0) }
        }.value
        if !scrambled.contains(false) {
            return "Diese ISO ist kopiergeschützt und kann nicht importiert werden."
        }

        let parsed = LibraryStore.parse(job.name)
        let usable = titles.indices.filter { !scrambled[$0] }
        let totalSize = Double(usable.reduce(Int64(0)) { $0 + titles[$1].size })
        var done: Double = 0
        var saved = 0
        var problems: [String] = []

        for index in titles.indices {
            let title = titles[index]
            let label = "Video \(index + 1) (\(ByteCountFormatter.string(fromByteCount: title.size, countStyle: .file)))"
            if scrambled[index] {
                problems.append("\(label): kopiergeschützt")
                continue
            }
            let scale = totalSize > 0 ? Double(title.size) / totalSize : 1 / Double(max(usable.count, 1))
            let temporary = library.folder.appendingPathComponent(".import-\(job.id.uuidString)-\(index).mp4")
            let input = "concat:" + title.vobs.map { $0.path }.joined(separator: "|")
            let result = await transcode(input: input, jobID: job.id, ffmpeg: ffmpeg, output: temporary, base: done, scale: scale)
            process = nil

            if finishIfCancelled(job, temporaries: [temporary]) { return nil }
            done += scale

            guard result.success else {
                try? FileManager.default.removeItem(at: temporary)
                problems.append("\(label): \(result.error ?? "Umwandlung fehlgeschlagen")")
                continue
            }
            let name = titles.count > 1 ? "\(parsed.title) \(index + 1)" : parsed.title
            let target = Self.uniqueURL(in: library.folder, base: Self.fileBaseName(title: name, year: parsed.year), ext: "mp4")
            if (try? FileManager.default.moveItem(at: temporary, to: target)) != nil {
                saved += 1
            } else {
                try? FileManager.default.removeItem(at: temporary)
                problems.append("\(label): konnte nicht gespeichert werden")
            }
        }

        guard saved > 0 else {
            return problems.isEmpty
                ? "Die Videos auf der ISO konnten nicht umgewandelt werden."
                : "Nichts importiert. " + problems.joined(separator: " · ")
        }
        complete(job)
        if !problems.isEmpty {
            update(job.id) { $0.note = "\(saved) von \(titles.count) Videos importiert. Übersprungen: " + problems.joined(separator: " · ") }
        }
        return nil
    }

    private func begin(_ job: ImportJob) {
        jobStartedAt = .now
        update(job.id) {
            $0.state = .converting
            $0.progress = 0
            $0.remaining = nil
        }
    }

    private func complete(_ job: ImportJob) {
        update(job.id) {
            $0.progress = 1
            $0.remaining = nil
            $0.state = .finished
        }
    }

    private func finishIfCancelled(_ job: ImportJob, temporaries: [URL]) -> Bool {
        guard cancelledJob == job.id else { return false }
        cancelledJob = nil
        for url in temporaries {
            try? FileManager.default.removeItem(at: url)
        }
        update(job.id) { $0.state = .cancelled }
        return true
    }

    private func transcode(input: String, jobID: UUID, ffmpeg: URL, output: URL, base: Double, scale: Double) async -> (success: Bool, error: String?) {
        let info = await Self.capture(ffmpeg, ["-hide_banner", "-nostdin", "-i", input])
        let duration = Self.parseDuration(info)
        let codec = Self.parseVideoCodec(info)

        var videoOptions: [[String]] = []
        if codec == "h264" {
            videoOptions.append(["-c:v", "copy"])
        } else if codec == "hevc" {
            videoOptions.append(["-c:v", "copy", "-tag:v", "hvc1"])
        }
        let filter = codec == "mpeg2video" ? ["-vf", "bwdif=mode=send_frame:deint=interlaced"] : []
        videoOptions.append(filter + ["-c:v", "h264_videotoolbox", "-b:v", "4500k", "-profile:v", "high", "-pix_fmt", "yuv420p"])
        videoOptions.append(filter + ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p"])

        var lastError: String?
        for video in videoOptions {
            if cancelledJob == jobID { return (false, nil) }
            var arguments = [
                "-hide_banner", "-nostdin", "-y",
                "-fflags", "+genpts",
                "-i", input,
                "-map", "0:v:0", "-map", "0:a:0?",
                "-sn", "-dn"
            ]
            arguments += video
            arguments += [
                "-c:a", "aac", "-b:a", "256k",
                "-movflags", "+faststart",
                "-progress", "pipe:1", "-nostats",
                output.path
            ]
            let progress = ProgressScale(duration: duration, base: base, scale: scale)
            let result = await run(ffmpeg, arguments: arguments, jobID: jobID, progress: progress)
            if result.success {
                return (true, nil)
            }
            lastError = result.error ?? lastError
            try? FileManager.default.removeItem(at: output)
        }
        return (false, lastError)
    }

    private func report(_ seconds: Double, jobID: UUID, progress scale: ProgressScale) {
        guard let duration = scale.duration, duration > 0 else { return }
        let fraction = min(max(seconds / duration, 0), 1)
        let progress = min(scale.base + fraction * scale.scale, 0.99)
        var remaining: Double?
        if let jobStartedAt, progress > 0.02 {
            let elapsed = Date().timeIntervalSince(jobStartedAt)
            remaining = elapsed * (1 - progress) / progress
        }
        update(jobID) {
            $0.progress = max($0.progress, progress)
            $0.remaining = remaining
        }
    }

    private func run(_ tool: URL, arguments: [String], jobID: UUID, progress: ProgressScale) async -> (success: Bool, error: String?) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(success: Bool, error: String?), Never>) in
            let log = LogBuffer()
            let process = Process()
            process.executableURL = tool
            process.arguments = arguments
            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                log.append(chunk)
            }
            outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let seconds = Self.parseProgress(String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in
                    self?.report(seconds, jobID: jobID, progress: progress)
                }
            }
            process.terminationHandler = { finished in
                outputPipe.fileHandleForReading.readabilityHandler = nil
                errorPipe.fileHandleForReading.readabilityHandler = nil
                let rest = errorPipe.fileHandleForReading.readDataToEndOfFile()
                log.append(rest)
                let ok = finished.terminationStatus == 0
                continuation.resume(returning: (ok, ok ? nil : Self.meaningfulLine(log.contents)))
            }
            do {
                try process.run()
                self.process = process
            } catch {
                continuation.resume(returning: (false, error.localizedDescription))
            }
        }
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

    nonisolated static func parseVideoCodec(_ text: String) -> String? {
        guard let match = text.firstMatch(of: #/Video: ([A-Za-z0-9_]+)/#) else { return nil }
        return String(match.1).lowercased()
    }

    nonisolated static func parseProgress(_ text: String) -> Double? {
        var value: Double?
        for line in text.split(separator: "\n") where line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms=") {
            if let raw = line.split(separator: "=").last, let micro = Double(raw) {
                value = micro / 1_000_000
            }
        }
        return value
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
