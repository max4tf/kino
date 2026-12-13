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

@Observable
@MainActor
final class MediaImporter {
    static let directExtensions: Set<String> = ["mp4", "m4v", "mov"]
    static let convertExtensions: Set<String> = ["mkv", "avi", "webm", "m2ts", "mts", "ts", "mpg", "mpeg", "vob", "wmv", "flv"]
    static var allExtensions: Set<String> { directExtensions.union(convertExtensions) }

    private(set) var jobs: [ImportJob] = []
    let ffmpegURL: URL?

    @ObservationIgnored private var running = false
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var cancelledJob: UUID?
    @ObservationIgnored private var startedAt: Date?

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
            if Self.directExtensions.contains(job.source.pathExtension.lowercased()) {
                await copy(job, library: library)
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
        update(job.id) {
            $0.state = .converting
            $0.progress = 0
            $0.remaining = nil
        }

        let info = await Self.capture(ffmpegURL, ["-hide_banner", "-nostdin", "-i", job.source.path])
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

        let temporary = library.folder.appendingPathComponent(".import-\(job.id.uuidString).mp4")
        var success = false
        for video in videoOptions {
            if cancelledJob == job.id { break }
            startedAt = .now
            update(job.id) {
                $0.progress = 0
                $0.remaining = nil
            }
            var arguments = [
                "-hide_banner", "-nostdin", "-y",
                "-i", job.source.path,
                "-map", "0:v:0", "-map", "0:a:0?",
                "-sn", "-dn"
            ]
            arguments += video
            arguments += [
                "-c:a", "aac", "-b:a", "256k",
                "-movflags", "+faststart",
                "-progress", "pipe:1", "-nostats",
                temporary.path
            ]
            success = await run(ffmpegURL, arguments: arguments, jobID: job.id, duration: duration)
            if success { break }
            try? FileManager.default.removeItem(at: temporary)
        }
        process = nil

        if cancelledJob == job.id {
            cancelledJob = nil
            try? FileManager.default.removeItem(at: temporary)
            update(job.id) { $0.state = .cancelled }
            return
        }
        guard success else {
            try? FileManager.default.removeItem(at: temporary)
            update(job.id) { $0.state = .failed("Die Datei konnte nicht umgewandelt werden.") }
            return
        }

        let parsed = LibraryStore.parse(job.name)
        let target = Self.uniqueURL(in: library.folder, base: Self.fileBaseName(title: parsed.title, year: parsed.year), ext: "mp4")
        do {
            try FileManager.default.moveItem(at: temporary, to: target)
            update(job.id) {
                $0.progress = 1
                $0.remaining = nil
                $0.state = .finished
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            update(job.id) { $0.state = .failed("Die Datei konnte nicht gespeichert werden.") }
        }
    }

    private func report(_ seconds: Double, jobID: UUID, duration: Double?) {
        guard let duration, duration > 0 else { return }
        let progress = min(max(seconds / duration, 0), 0.99)
        var remaining: Double?
        if let startedAt, progress > 0.02 {
            let elapsed = Date().timeIntervalSince(startedAt)
            remaining = elapsed * (1 - progress) / progress
        }
        update(jobID) {
            $0.progress = progress
            $0.remaining = remaining
        }
    }

    private func run(_ tool: URL, arguments: [String], jobID: UUID, duration: Double?) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let process = Process()
            process.executableURL = tool
            process.arguments = arguments
            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                if handle.availableData.isEmpty {
                    handle.readabilityHandler = nil
                }
            }
            outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let seconds = Self.parseProgress(String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in
                    self?.report(seconds, jobID: jobID, duration: duration)
                }
            }
            process.terminationHandler = { finished in
                outputPipe.fileHandleForReading.readabilityHandler = nil
                errorPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(returning: finished.terminationStatus == 0)
            }
            do {
                try process.run()
                self.process = process
            } catch {
                continuation.resume(returning: false)
            }
        }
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
