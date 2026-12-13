import AppKit
import Foundation
import Observation
import SwiftData
import UniformTypeIdentifiers

struct DVDDisc: Equatable {
    let volumeURL: URL
    let name: String
    let vobs: [URL]
    let size: Int64
    let titleCount: Int
}

struct ImportMetadata {
    let title: String
    let year: Int?
    let genre: String
    let kind: MovieKind
    let cover: NSImage?
}

@Observable
@MainActor
final class DVDImporter {
    enum Phase: Equatable {
        case idle
        case converting
        case saving
        case finished
        case failed(String)
    }

    enum StepState {
        case done
        case active
        case pending
    }

    private(set) var disc: DVDDisc?
    private(set) var duration: Double?
    private(set) var audioLayout: String?
    private(set) var isProtected = false
    private(set) var phase: Phase = .idle
    private(set) var progress: Double = 0
    private(set) var remaining: Double?

    var title = ""
    var year = ""
    var genre = ""
    var kind: MovieKind = .home
    var cover: NSImage?
    var ejectWhenDone = false

    let ffmpegURL: URL?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var temporaryOutput: URL?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var cancelled = false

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

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
            observers.append(token)
        }
        refresh()
    }

    var isBusy: Bool {
        phase == .converting || phase == .saving
    }

    var canStart: Bool {
        disc != nil && !isProtected && ffmpegURL != nil && !isBusy && !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var discDetails: String {
        guard let disc else { return "Leg eine DVD in das Laufwerk ein." }
        var parts = [ByteCountFormatter.string(fromByteCount: disc.size, countStyle: .file)]
        parts.append("\(disc.titleCount) Titel")
        if let duration { parts.append(duration.runtimeText) }
        if let audioLayout { parts.append(audioLayout) }
        return parts.joined(separator: " · ")
    }

    var phaseTitle: String {
        switch phase {
        case .idle: disc == nil ? "Warte auf DVD" : "Bereit zum Import"
        case .converting: "Wird umgewandelt …"
        case .saving: "Wird gespeichert …"
        case .finished: "Fertig importiert"
        case .failed: "Import fehlgeschlagen"
        }
    }

    var progressText: String {
        switch phase {
        case .converting:
            let percent = Int((progress * 100).rounded())
            if let remaining {
                let minutes = max(1, Int((remaining / 60).rounded()))
                return "\(percent) % · noch ca. \(minutes) Min."
            }
            return "\(percent) %"
        case .saving:
            return "100 %"
        case .finished:
            return "In der Mediathek"
        default:
            return ""
        }
    }

    var errorMessage: String? {
        if case .failed(let message) = phase { return message }
        return nil
    }

    func step(_ index: Int) -> StepState {
        switch phase {
        case .idle, .failed:
            return index == 0 && disc != nil ? .done : .pending
        case .converting:
            return index == 0 ? .done : (index == 1 ? .active : .pending)
        case .saving:
            return index < 2 ? .done : .active
        case .finished:
            return .done
        }
    }

    func refresh() {
        guard !isBusy else { return }
        let found = Self.findDisc()
        guard found != disc else { return }
        disc = found
        duration = nil
        audioLayout = nil
        isProtected = false
        guard let found else { return }
        phase = .idle
        progress = 0
        remaining = nil
        let parsed = LibraryStore.parse(found.name)
        title = parsed.title.capitalized(with: Locale(identifier: "de_DE"))
        year = parsed.year.map { String($0) } ?? ""
        genre = ""
        cover = nil
        Task { await probe(found) }
        Task { await checkProtection(found) }
    }

    private func checkProtection(_ disc: DVDDisc) async {
        let vobs = disc.vobs
        let protected = await Task.detached(priority: .userInitiated) {
            vobs.prefix(2).contains { Self.isScrambled($0) }
        }.value
        guard self.disc == disc else { return }
        isProtected = protected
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

    func chooseCover() {
        let panel = NSOpenPanel()
        panel.title = "Cover auswählen"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) {
            cover = image
        }
    }

    func start(library: LibraryStore, context: ModelContext) {
        guard let disc, let ffmpegURL, !isBusy else { return }
        cancelled = false
        let cleanTitle = title.trimmingCharacters(in: .whitespaces)
        let yearValue = Int(year.trimmingCharacters(in: .whitespaces))
        let metadata = ImportMetadata(
            title: cleanTitle.isEmpty ? disc.name : cleanTitle,
            year: yearValue,
            genre: genre.trimmingCharacters(in: .whitespaces),
            kind: kind,
            cover: cover
        )
        let temporary = library.folder.appendingPathComponent(".import-\(UUID().uuidString).mp4")
        temporaryOutput = temporary
        phase = .converting
        progress = 0
        remaining = nil

        Task {
            let encoders: [[String]] = [
                ["-c:v", "h264_videotoolbox", "-b:v", "3000k", "-profile:v", "high"],
                ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20"]
            ]
            var success = false
            for encoder in encoders {
                if cancelled { break }
                startedAt = .now
                progress = 0
                success = await convert(disc: disc, ffmpeg: ffmpegURL, encoder: encoder, output: temporary)
                if success { break }
                try? FileManager.default.removeItem(at: temporary)
            }
            process = nil

            if cancelled {
                removeTemporary()
                phase = .idle
                progress = 0
                return
            }
            guard success else {
                removeTemporary()
                phase = .failed("Die DVD konnte nicht umgewandelt werden. Sie ist kopiergeschützt oder nicht lesbar.")
                return
            }

            phase = .saving
            progress = 1
            let target = Self.uniqueURL(in: library.folder, base: Self.fileBaseName(title: metadata.title, year: metadata.year))
            do {
                try FileManager.default.moveItem(at: temporary, to: target)
            } catch {
                removeTemporary()
                phase = .failed("Die Datei konnte nicht in der Mediathek gespeichert werden.")
                return
            }
            temporaryOutput = nil
            await library.scan(context: context)
            library.apply(metadata, toFileNamed: target.lastPathComponent, context: context)
            phase = .finished
            if ejectWhenDone {
                eject()
            }
        }
    }

    func cancel() {
        guard isBusy else { return }
        cancelled = true
        process?.terminate()
    }

    func eject() {
        guard let disc else { return }
        try? NSWorkspace.shared.unmountAndEjectDevice(at: disc.volumeURL)
    }

    func reset() {
        guard !isBusy else { return }
        phase = .idle
        progress = 0
        remaining = nil
        ejectWhenDone = false
    }

    private func removeTemporary() {
        if let temporaryOutput {
            try? FileManager.default.removeItem(at: temporaryOutput)
        }
        temporaryOutput = nil
    }

    private func probe(_ disc: DVDDisc) async {
        guard let ffmpegURL else { return }
        let output = await Self.capture(ffmpegURL, ["-hide_banner", "-nostdin", "-i", Self.concatInput(disc)])
        guard self.disc == disc else { return }
        duration = Self.parseDuration(output)
        audioLayout = Self.parseAudio(output)
    }

    private func update(seconds: Double, total: Double) {
        guard phase == .converting, total > 0 else { return }
        progress = min(max(seconds / total, 0), 0.99)
        if let startedAt, progress > 0.02 {
            let elapsed = Date().timeIntervalSince(startedAt)
            remaining = elapsed * (1 - progress) / progress
        }
    }

    private func convert(disc: DVDDisc, ffmpeg: URL, encoder: [String], output: URL) async -> Bool {
        let total = duration ?? Double(disc.size) * 8 / 5_000_000
        var arguments = [
            "-hide_banner", "-nostdin", "-y",
            "-fflags", "+genpts",
            "-i", Self.concatInput(disc),
            "-map", "0:v:0", "-map", "0:a:0?",
            "-vf", "bwdif=mode=send_frame:deint=interlaced"
        ]
        arguments += encoder
        arguments += [
            "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-ac", "2",
            "-movflags", "+faststart",
            "-progress", "pipe:1", "-nostats",
            output.path
        ]

        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let process = Process()
            process.executableURL = ffmpeg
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
                    self?.update(seconds: seconds, total: total)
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

    nonisolated static func findDisc() -> DVDDisc? {
        let fileManager = FileManager.default
        let volumes = fileManager.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeLocalizedNameKey],
            options: [.skipHiddenVolumes]
        ) ?? []

        for volume in volumes {
            let videoTS = volume.appendingPathComponent("VIDEO_TS", isDirectory: true)
            guard let files = try? fileManager.contentsOfDirectory(at: videoTS, includingPropertiesForKeys: [.fileSizeKey]) else {
                continue
            }
            var groups: [String: [(url: URL, size: Int64)]] = [:]
            for file in files {
                let name = file.lastPathComponent.uppercased()
                guard name.hasPrefix("VTS_"), name.hasSuffix(".VOB"), !name.hasSuffix("_0.VOB") else { continue }
                let key = String(name.prefix(6))
                let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                groups[key, default: []].append((url: file, size: size))
            }
            let totals = groups.mapValues { parts in parts.reduce(Int64(0)) { $0 + $1.size } }
            guard let mainKey = totals.max(by: { $0.value < $1.value })?.key, let parts = groups[mainKey] else {
                continue
            }
            let sorted = parts.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
            let name = (try? volume.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? volume.lastPathComponent
            return DVDDisc(
                volumeURL: volume,
                name: name,
                vobs: sorted.map { $0.url },
                size: totals[mainKey] ?? 0,
                titleCount: groups.count
            )
        }
        return nil
    }

    nonisolated static func concatInput(_ disc: DVDDisc) -> String {
        "concat:" + disc.vobs.map { $0.path }.joined(separator: "|")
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

    nonisolated static func parseAudio(_ text: String) -> String? {
        guard let line = text.split(separator: "\n").first(where: { $0.contains("Audio:") }) else { return nil }
        if line.contains("5.1") { return "5.1" }
        if line.contains("stereo") { return "Stereo" }
        if line.contains("mono") { return "Mono" }
        return nil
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
        if let year { return "\(safe) (\(year))" }
        return safe
    }

    nonisolated static func uniqueURL(in folder: URL, base: String) -> URL {
        var candidate = folder.appendingPathComponent("\(base).mp4")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(counter).mp4")
            counter += 1
        }
        return candidate
    }
}
