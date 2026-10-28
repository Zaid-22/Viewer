import Foundation
import zlib

/// Bounded, read-only ZIP reader. No entries are extracted to disk.
struct ZIPArchive {
    private let data: Data
    private var entries: [String: Entry] = [:]
    private struct Entry { let method: UInt16; let compressed: Int; let size: Int; let offset: Int; let crc: UInt32 }
    init(url: URL) throws { try self.init(data: Data(contentsOf: url, options: .mappedIfSafe)) }
    init(data: Data) throws {
        self.data = data
        guard data.count >= 22 else { throw ReaderError.invalid("The DOCX archive is truncated.") }
        func u16(_ p: Int) -> UInt16 { UInt16(data[p]) | UInt16(data[p+1]) << 8 }
        func u32(_ p: Int) -> UInt32 { UInt32(u16(p)) | UInt32(u16(p+2)) << 16 }
        let lower = max(0, data.count - 65_557)
        guard let end = stride(from: data.count - 22, through: lower, by: -1).first(where: { u32($0) == 0x06054b50 && $0 + 22 + Int(u16($0 + 20)) == data.count }) else {
            throw ReaderError.invalid("The file is not a valid DOCX ZIP archive.")
        }
        guard u16(end + 4) == 0, u16(end + 6) == 0, u16(end + 8) == u16(end + 10), u16(end + 10) < 10_000 else { throw ReaderError.tooLarge }
        var position = Int(u32(end + 16))
        var totalSize = 0
        for _ in 0..<Int(u16(end + 10)) {
            try Task.checkCancellation()
            guard position >= 0, position + 46 <= data.count, u32(position) == 0x02014b50 else { throw ReaderError.invalid("The archive directory is damaged.") }
            let flags = u16(position + 8), method = u16(position + 10)
            let compressed = Int(u32(position + 20)), size = Int(u32(position + 24))
            let nameLength = Int(u16(position + 28)), extra = Int(u16(position + 30)), comment = Int(u16(position + 32))
            guard position + 46 + nameLength + extra + comment <= data.count else { throw ReaderError.invalid("An archive entry is truncated.") }
            guard flags & 1 == 0 else { throw ReaderError.invalid("Encrypted Word documents aren’t supported. Save an unencrypted copy in Word.") }
            totalSize += size
            guard size <= 64 * 1024 * 1024, totalSize <= 256 * 1024 * 1024 else { throw ReaderError.tooLarge }
            let name = String(decoding: data[(position + 46)..<(position + 46 + nameLength)], as: UTF8.self)
            guard !name.hasPrefix("/"), !name.split(separator: "/").contains(".."), entries[name] == nil else { throw ReaderError.invalid("The archive contains unsafe or duplicate paths.") }
            entries[name] = Entry(method: method, compressed: compressed, size: size, offset: Int(u32(position + 42)), crc: u32(position + 16))
            position += 46 + nameLength + extra + comment
        }
    }
    var names: [String] { Array(entries.keys) }
    func read(_ name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        func u16(_ p: Int) -> Int { Int(data[p]) | Int(data[p+1]) << 8 }
        let offset = entry.offset
        guard offset >= 0, offset + 30 <= data.count, data[offset..<offset+4].elementsEqual([0x50,0x4b,0x03,0x04]) else { throw ReaderError.invalid("An archive entry is damaged.") }
        let start = offset + 30 + u16(offset + 26) + u16(offset + 28)
        guard start <= data.count, entry.compressed <= data.count - start else { throw ReaderError.invalid("An archive entry is incomplete.") }
        let input = data.subdata(in: start..<start+entry.compressed)
        let output: Data
        if entry.method == 0 { output = input }
        else if entry.method == 8 {
            var buffer = Data(count: max(1, entry.size))
            var stream = z_stream()
            guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw ReaderError.invalid("ZIP decompression failed.") }
            defer { inflateEnd(&stream) }
            let result = input.withUnsafeBytes { inputBytes in
                buffer.withUnsafeMutableBytes { outputBytes in
                    stream.next_in = UnsafeMutablePointer(mutating: inputBytes.bindMemory(to: Bytef.self).baseAddress)
                    stream.avail_in = uInt(input.count)
                    stream.next_out = outputBytes.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(max(1, entry.size))
                    return inflate(&stream, Z_FINISH)
                }
            }
            guard result == Z_STREAM_END, stream.total_out == entry.size else { throw ReaderError.invalid("ZIP decompression failed or exceeds its declared size.") }
            output = buffer.prefix(entry.size)
        } else { throw ReaderError.invalid("This DOCX uses an unsupported ZIP compression method.") }
        let checksum = output.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(output.count)) }
        guard output.count == entry.size, UInt32(checksum) == entry.crc else { throw ReaderError.invalid("An archive entry failed its integrity check.") }
        return output
    }
}
