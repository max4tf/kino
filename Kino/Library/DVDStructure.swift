import Foundation

struct DVDTitle: Equatable {
    let vtsNumber: Int
    let pgcNumber: Int
    let duration: Double
    let cells: [ClosedRange<UInt32>]

    var sectorCount: UInt64 {
        cells.reduce(UInt64(0)) { $0 + UInt64($1.upperBound - $1.lowerBound) + 1 }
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

final class SectorReader {
    private let files: [(handle: FileHandle, sectors: UInt64)]

    init?(urls: [URL]) {
        var list: [(handle: FileHandle, sectors: UInt64)] = []
        for url in urls {
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            let size = (try? handle.seekToEnd()) ?? 0
            list.append((handle: handle, sectors: size / DVDStructure.sectorSize))
        }
        files = list
    }

    deinit {
        for file in files {
            try? file.handle.close()
        }
    }

    func read(from start: UInt64, count: UInt64, consumer: (Data) -> Bool) -> Bool {
        var sector = start
        var remaining = count
        var index = 0
        var base: UInt64 = 0
        while index < files.count && sector >= base + files[index].sectors {
            base += files[index].sectors
            index += 1
        }
        while remaining > 0 && index < files.count {
            let file = files[index]
            let offset = sector - base
            let take = min(remaining, file.sectors - offset, 512)
            guard take > 0,
                  (try? file.handle.seek(toOffset: offset * DVDStructure.sectorSize)) != nil,
                  let data = try? file.handle.read(upToCount: Int(take * DVDStructure.sectorSize)),
                  !data.isEmpty
            else { return true }
            if !consumer(data) { return false }
            let got = UInt64(data.count) / DVDStructure.sectorSize
            if got == 0 { return true }
            sector += got
            remaining -= min(got, remaining)
            if sector >= base + file.sectors {
                base += file.sectors
                index += 1
            }
        }
        return true
    }
}

enum DVDStructure {
    static let sectorSize: UInt64 = 2048

    static func videoTSFolder(in mount: URL) -> URL? {
        let entries = (try? FileManager.default.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)) ?? []
        return entries.first { $0.lastPathComponent.uppercased() == "VIDEO_TS" }
    }

    static func titleVOBs(in videoTS: URL, vts: Int) -> [URL] {
        let prefix = String(format: "VTS_%02d_", vts)
        let files = (try? FileManager.default.contentsOfDirectory(at: videoTS, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter {
                let name = $0.lastPathComponent.uppercased()
                return name.hasPrefix(prefix) && name.hasSuffix(".VOB") && !name.hasSuffix("_0.VOB")
            }
            .sorted { $0.lastPathComponent.uppercased() < $1.lastPathComponent.uppercased() }
    }

    static func titles(in videoTS: URL) -> [DVDTitle] {
        let files = (try? FileManager.default.contentsOfDirectory(at: videoTS, includingPropertiesForKeys: nil)) ?? []
        var result: [DVDTitle] = []
        for file in files {
            let name = file.lastPathComponent.uppercased()
            guard name.hasPrefix("VTS_"), name.hasSuffix("_0.IFO"),
                  let number = Int(name.dropFirst(4).prefix(2)),
                  let data = try? Data(contentsOf: file),
                  data.count > 0x100
            else { continue }
            let bytes = [UInt8](data)
            guard String(bytes: bytes[0..<12], encoding: .ascii) == "DVDVIDEO-VTS" else { continue }

            let table = Int(be32(bytes, 0xCC)) * Int(sectorSize)
            guard table > 0, table + 8 <= bytes.count else { continue }
            let count = Int(be16(bytes, table))

            for index in 0..<count {
                let pointer = table + 8 + index * 8
                guard pointer + 8 <= bytes.count else { break }
                let pgc = table + Int(be32(bytes, pointer + 4))
                guard pgc + 0xEC <= bytes.count else { continue }
                let cellCount = Int(bytes[pgc + 3])
                let duration = bcdTime(bytes, pgc + 4)
                let playback = Int(be16(bytes, pgc + 0xE8))
                guard cellCount > 0, playback > 0 else { continue }

                var cells: [ClosedRange<UInt32>] = []
                for cellIndex in 0..<cellCount {
                    let cell = pgc + playback + cellIndex * 24
                    guard cell + 24 <= bytes.count else { break }
                    let blockMode = (bytes[cell] >> 6) & 0x03
                    if blockMode > 1 { continue }
                    let first = be32(bytes, cell + 0x08)
                    let last = be32(bytes, cell + 0x14)
                    guard last >= first else { continue }
                    cells.append(first...last)
                }
                guard !cells.isEmpty else { continue }
                result.append(DVDTitle(vtsNumber: number, pgcNumber: index + 1, duration: duration, cells: cells))
            }
        }
        return result
    }

    static func selectTitles(_ titles: [DVDTitle]) -> [DVDTitle] {
        let ordered = titles.sorted { ($0.vtsNumber, $0.pgcNumber) < ($1.vtsNumber, $1.pgcNumber) }
        var unique: [DVDTitle] = []
        for title in ordered where title.duration >= 60 {
            if !unique.contains(where: { $0.vtsNumber == title.vtsNumber && $0.cells == title.cells }) {
                unique.append(title)
            }
        }
        if unique.isEmpty, let largest = ordered.max(by: { $0.sectorCount < $1.sectorCount }), largest.sectorCount > 25_000 {
            return [largest]
        }
        guard let longest = unique.max(by: { $0.duration < $1.duration }) else { return [] }
        if longest.duration >= 1800 {
            return [longest]
        }
        return unique
    }

    static func extract(
        _ title: DVDTitle,
        videoTS: URL,
        ffmpeg: URL,
        output: URL,
        cancel: CancelFlag,
        progress: (Double) -> Void
    ) -> (success: Bool, error: String?) {
        let vobs = titleVOBs(in: videoTS, vts: title.vtsNumber)
        guard !vobs.isEmpty, let reader = SectorReader(urls: vobs) else {
            return (false, "Videodateien nicht gefunden")
        }

        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = [
            "-hide_banner", "-loglevel", "error", "-y",
            "-fflags", "+genpts+discardcorrupt",
            "-probesize", "200M", "-analyzeduration", "200M",
            "-f", "mpeg", "-i", "pipe:0",
            "-map", "0:v:0", "-map", "0:a?",
            "-c", "copy",
            "-avoid_negative_ts", "make_zero",
            "-f", "matroska",
            output.path
        ]
        let input = Pipe()
        let errorPipe = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe
        let log = LogBuffer()
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                log.append(chunk)
            }
        }

        do {
            try process.run()
        } catch {
            return (false, error.localizedDescription)
        }

        let writer = input.fileHandleForWriting
        let total = Double(max(title.sectorCount, 1))
        var written: UInt64 = 0
        var lastReport = Date.distantPast
        var completed = true

        for cell in title.cells {
            let delivered = reader.read(from: UInt64(cell.lowerBound), count: UInt64(cell.upperBound - cell.lowerBound) + 1) { chunk in
                if cancel.isCancelled { return false }
                do {
                    try writer.write(contentsOf: chunk)
                } catch {
                    return false
                }
                written += UInt64(chunk.count) / sectorSize
                if Date().timeIntervalSince(lastReport) > 0.25 {
                    lastReport = .now
                    progress(min(Double(written) / total, 1))
                }
                return true
            }
            if !delivered {
                completed = false
                break
            }
        }

        try? writer.close()
        if !completed || cancel.isCancelled {
            process.terminate()
        }
        process.waitUntilExit()
        errorPipe.fileHandleForReading.readabilityHandler = nil
        log.append(errorPipe.fileHandleForReading.readDataToEndOfFile())

        let success = completed && !cancel.isCancelled && process.terminationStatus == 0
        return (success, success ? nil : MediaImporter.meaningfulLine(log.contents) ?? "Zusammensetzen fehlgeschlagen")
    }

    private static func bcdTime(_ bytes: [UInt8], _ offset: Int) -> Double {
        func bcd(_ value: UInt8) -> Int {
            Int(value >> 4) * 10 + Int(value & 0x0F)
        }
        let fps: Double = (bytes[offset + 3] >> 6) == 3 ? 29.97 : 25
        let seconds = bcd(bytes[offset]) * 3600 + bcd(bytes[offset + 1]) * 60 + bcd(bytes[offset + 2])
        return Double(seconds) + Double(bcd(bytes[offset + 3] & 0x3F)) / fps
    }

    private static func be16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    private static func be32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }
}
