import CZlib
import Foundation

struct ConversionError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Array where Element == UInt8 {
    func hasSignature(_ signature: String) -> Bool {
        starts(with: signature.utf8)
    }

    func uint16(at offset: Int) -> Int {
        Int(self[offset]) | (Int(self[offset + 1]) << 8)
    }

    func uint32(at offset: Int) -> Int {
        uint16(at: offset) | (uint16(at: offset + 2) << 16)
    }

    mutating func setUInt16(_ value: Int, at offset: Int) {
        self[offset] = UInt8(truncatingIfNeeded: value)
        self[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    mutating func setUInt32(_ value: Int, at offset: Int) {
        setUInt16(value, at: offset)
        setUInt16(value >> 16, at: offset + 2)
    }

    mutating func appendUInt32(_ value: Int) {
        let offset = count
        append(contentsOf: [0, 0, 0, 0])
        setUInt32(value, at: offset)
    }

    func string(at offset: Int, length: Int) -> String {
        let bytes = self[offset..<(offset + length)].prefix { $0 != 0 }
        return String(bytes: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self)
    }

    func checkedRange(start: Int, size: Int, label: String) throws -> Range<Int> {
        guard start >= 0, size >= 0, start <= count, size <= count - start else {
            throw ConversionError("\(label) extends past the end of the file.")
        }
        return start..<(start + size)
    }
}

struct SaveArchive {
    struct Entry: Equatable {
        let name: String
        var data: [UInt8]
    }

    static let maxMemberSize = 64 * 1024 * 1024
    private static let maxExpandedSize = 512 * 1024 * 1024

    let entries: [Entry]

    init(entries: [Entry]) { self.entries = entries }

    init(data: [UInt8]) throws {
        guard data.hasSignature("SAV V1.0") else {
            throw ConversionError("BALDUR.SAV is missing its SAV V1.0 signature.")
        }
        var entries: [Entry] = []
        var names: Set<String> = []
        var expandedSize = 0
        var offset = 8

        while offset < data.count {
            _ = try data.checkedRange(start: offset, size: 4, label: "Archive name length")
            let nameLength = data.uint32(at: offset)
            offset += 4
            let nameRange = try data.checkedRange(start: offset, size: nameLength, label: "Archive member name")
            guard (2...255).contains(nameLength), data[nameRange].last == 0,
                  !data[nameRange].dropLast().contains(0),
                  let name = String(bytes: data[nameRange].dropLast(), encoding: .ascii),
                  !name.contains("/"), !name.contains("\\"), name.contains("."),
                  names.insert(name.lowercased()).inserted else {
                throw ConversionError("The archive has an invalid or duplicate member name.")
            }
            offset += nameLength
            _ = try data.checkedRange(start: offset, size: 8, label: "Archive member sizes")
            let expected = data.uint32(at: offset)
            let compressed = data.uint32(at: offset + 4)
            offset += 8
            let payload = try data.checkedRange(start: offset, size: compressed, label: name)
            guard expected <= Self.maxMemberSize, expected <= Self.maxExpandedSize - expandedSize else {
                throw ConversionError("The archive expands beyond the supported size.")
            }
            let entry = try Self.inflate(Array(data[payload]), size: expected, name: name)
            entries.append(Entry(name: name.lowercased(), data: entry))
            expandedSize += expected
            offset += compressed
        }
        self.entries = entries
    }

    subscript(name: String) -> [UInt8]? {
        entries.first(where: { $0.name == name })?.data
    }

    func encode() throws -> [UInt8] {
        var data = Array("SAV V1.0".utf8)
        for entry in entries {
            guard let dot = entry.name.lastIndex(of: ".") else {
                throw ConversionError("The archive member \(entry.name) has no extension.")
            }
            let name = entry.name[..<dot].uppercased() + entry.name[dot...].lowercased()
            let compressed = try Self.deflate(entry.data, name: name)
            data.appendUInt32(name.utf8.count + 1)
            data.append(contentsOf: name.utf8)
            data.append(0)
            data.appendUInt32(entry.data.count)
            data.appendUInt32(compressed.count)
            data.append(contentsOf: compressed)
        }
        return data
    }

    private static func inflate(_ data: [UInt8], size: Int, name: String) throws -> [UInt8] {
        var output = [UInt8](repeating: 0, count: max(1, size))
        var written = uLongf(output.count)
        var consumed = uLong(data.count)
        let status = output.withUnsafeMutableBufferPointer { target in
            data.withUnsafeBufferPointer { source in
                uncompress2(target.baseAddress, &written, source.baseAddress, &consumed)
            }
        }
        guard status == Z_OK, written == size, consumed == data.count else {
            throw ConversionError("Could not decompress \(name) from the save archive.")
        }
        return size == 0 ? [] : output
    }

    private static func deflate(_ data: [UInt8], name: String) throws -> [UInt8] {
        var written = compressBound(uLong(data.count))
        var output = [UInt8](repeating: 0, count: Int(written))
        let status = output.withUnsafeMutableBufferPointer { target in
            data.withUnsafeBufferPointer { source in
                compress2(target.baseAddress, &written, source.baseAddress, uLong(data.count), Z_DEFAULT_COMPRESSION)
            }
        }
        guard status == Z_OK else {
            throw ConversionError("Could not compress \(name) for the save archive.")
        }
        return Array(output.prefix(Int(written)))
    }
}
