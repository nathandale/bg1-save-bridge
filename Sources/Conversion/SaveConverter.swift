import Darwin
import Foundation

enum SaveFolderRole: String, CaseIterable {
    case classic, reference, output
}

enum SaveConverter {
    struct Result {
        let slot: URL
        let partyCount: Int
        let journalCount: Int
        let areaCount: Int
        let storeCount: Int

        var displayName: String { String(slot.lastPathComponent.dropFirst(10)) }
    }

    private static let headerSize = 0xB4
    private static let actorSize = 0x160
    private static let familiarSize = 400
    private static let archiveSizeLimit = 256 * 1024 * 1024

    private struct ClassicSlot {
        let game: [UInt8]
        let partyCount: Int
        let activePartySlot: Int
        let area: String
        let journal: Range<Int>
        let archive: SaveArchive
        let mapEntries: [String: Int]
        let worldMap: [UInt8]
        let previews: [String: [UInt8]]
    }

    private struct ReferenceSlot {
        let familiar: [UInt8]
        let mapEntries: [String: Int]
        let worldMap: [UInt8]
        let emptyOverrides: [UInt8]?
    }

    static func checkFolder(_ folder: URL, for role: SaveFolderRole) throws -> String {
        let folder = folder.standardizedFileURL.resolvingSymlinksInPath()
        switch role {
        case .classic:
            let slot = try readClassicSlot(at: folder)
            let members = slot.partyCount == 1 ? "1 party member" : "\(slot.partyCount) party members"
            return "Classic save verified · \(members) · Area \(slot.area)"
        case .reference:
            _ = try readReferenceSlot(at: folder)
            return "Main-campaign BG:EE reference verified"
        case .output:
            _ = try outputContents(at: folder)
            return "Output folder is readable and writable"
        }
    }

    static func convert(classic: URL, template: URL, output: URL) throws -> Result {
        let classic = classic.standardizedFileURL.resolvingSymlinksInPath()
        let template = template.standardizedFileURL.resolvingSymlinksInPath()
        let output = output.standardizedFileURL.resolvingSymlinksInPath()
        guard classic != template else {
            throw ConversionError("Choose a Classic save and a separate BG:EE reference save.")
        }
        guard output != classic, output != template,
              !output.path.hasPrefix(classic.path + "/"), !output.path.hasPrefix(template.path + "/") else {
            throw ConversionError("Choose an output folder outside both selected save slots.")
        }
        let source = try readClassicSlot(at: classic)
        let reference = try readReferenceSlot(at: template)
        let destination = try outputSlot(in: output, namedFor: classic.lastPathComponent)
        let game = convertGame(source, with: reference)
        let worldMap = try mergeWorldMap(source, into: reference)
        var entries = source.archive.entries
        entries.append(.init(name: "worldmap.wmp", data: worldMap))
        if let overrides = reference.emptyOverrides {
            entries.append(.init(name: "default.toh", data: overrides))
        }

        let archive = try SaveArchive(entries: entries).encode()
        guard try SaveArchive(data: archive).entries == entries else {
            throw ConversionError("The converted archive failed verification.")
        }
        var payloads = source.previews
        payloads["BALDUR.gam"] = game
        payloads["BALDUR.SAV"] = archive
        try install(payloads, at: destination)
        return Result(slot: destination, partyCount: source.partyCount, journalCount: source.journal.count / 12,
                      areaCount: source.archive.entries.filter { $0.name.hasSuffix(".are") }.count,
                      storeCount: source.archive.entries.filter { $0.name.hasSuffix(".sto") }.count)
    }

    private static func readClassicSlot(at folder: URL) throws -> ClassicSlot {
        let originals = try slotFiles(at: folder)
        guard !originals.keys.contains(where: { $0.hasSuffix(".toh") || $0.hasSuffix(".tot") }) else {
            throw ConversionError("This Classic save contains custom text files. This version supports the standard journal and map text.")
        }

        let classicGame = try read("baldur.gam", from: originals)
        let (partyCount, activePartySlot, area, journal) = try readClassicGame(classicGame)
        let classicArchive = try SaveArchive(data: read("baldur.sav", from: originals, limit: archiveSizeLimit))
        guard classicArchive.entries.allSatisfy({
            ($0.name.hasSuffix(".are") && $0.data.hasSignature("AREAV1.0")) ||
            ($0.name.hasSuffix(".sto") && $0.data.hasSignature("STORV1.0"))
        }) else {
            throw ConversionError("The Classic archive contains an unsupported area, store, or custom text record.")
        }
        guard classicArchive["\(area.lowercased()).are"] != nil else {
            throw ConversionError("The Classic archive is missing its current area (\(area)).")
        }
        let worldMap = try read("worldmap.wmp", from: originals)
        let mapEntries = try worldMapEntries(worldMap)
        let preview = try read("baldur.bmp", from: originals)
        guard preview.hasSignature("BM") else {
            throw ConversionError("The Classic save preview is missing its bitmap signature.")
        }
        var previews = ["BALDUR.bmp": preview]
        for index in 0..<6 where originals["portrt\(index).bmp"] != nil {
            let portrait = try read("portrt\(index).bmp", from: originals)
            guard portrait.hasSignature("BM") else {
                throw ConversionError("PORTRT\(index).BMP is missing its bitmap signature.")
            }
            previews["PORTRT\(index).bmp"] = portrait
        }
        return ClassicSlot(game: classicGame, partyCount: partyCount, activePartySlot: activePartySlot,
                           area: area, journal: journal, archive: classicArchive, mapEntries: mapEntries,
                           worldMap: worldMap, previews: previews)
    }

    private static func readReferenceSlot(at folder: URL) throws -> ReferenceSlot {
        let reference = try slotFiles(at: folder)
        let templateGame = try read("baldur.gam", from: reference)
        let familiar = try readReferenceGame(templateGame)
        let templateArchive = try SaveArchive(data: read("baldur.sav", from: reference, limit: archiveSizeLimit))
        guard let enhancedMap = templateArchive["worldmap.wmp"] else {
            throw ConversionError("The BG:EE reference save needs a world map inside BALDUR.SAV. Choose a fresh main-campaign save.")
        }
        let mapEntries = try worldMapEntries(enhancedMap)
        var emptyOverrides: [UInt8]?
        if let overrides = templateArchive["default.toh"] {
            guard overrides.count >= 20, overrides.hasSignature("TLK "), overrides.uint32(at: 4) == 2,
                  overrides.uint32(at: 16) == 20 else {
                throw ConversionError("The BG:EE reference save uses an unsupported text override format.")
            }
            var header = Array(overrides.prefix(20))
            header.setUInt32(0, at: 12)
            emptyOverrides = header
        }
        return ReferenceSlot(familiar: familiar, mapEntries: mapEntries, worldMap: enhancedMap,
                             emptyOverrides: emptyOverrides)
    }

    private static func slotFiles(at folder: URL) throws -> [String: URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw ConversionError("Choose a folder for an individual save slot.")
        }
        let children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        var files: [String: URL] = [:]
        for child in children {
            let info = try child.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            let name = child.lastPathComponent.lowercased()
            guard files.updateValue(child, forKey: name) == nil else {
                throw ConversionError("\(folder.lastPathComponent) contains duplicate files named \(name).")
            }
        }
        return files
    }

    private static func read(_ name: String, from files: [String: URL],
                             limit: Int = SaveArchive.maxMemberSize) throws -> [UInt8] {
        guard let path = files[name] else {
            throw ConversionError("A selected save slot is missing \(name.uppercased()). Choose the numbered slot folder.")
        }
        let contents = try Data(contentsOf: path, options: .mappedIfSafe)
        guard contents.count <= limit else {
            throw ConversionError("\(name.uppercased()) exceeds the supported file size.")
        }
        return Array(contents)
    }

    private static func readClassicGame(_ classic: [UInt8]) throws -> (Int, Int, String, Range<Int>) {
        guard classic.count >= headerSize, classic.hasSignature("GAMEV1.1"),
              classic[0x68..<headerSize].allSatisfy({ $0 == 0 }) else {
            throw ConversionError("The source must be an original BG1 single-player save with a supported GAMEV1.1 header.")
        }
        let partyOffset = classic.uint32(at: 0x20)
        let partyCount = classic.uint32(at: 0x24)
        let area = classic.string(at: 0x58, length: 8)
        guard (1...6).contains(partyCount), partyOffset >= headerSize, !area.isEmpty else {
            throw ConversionError("The Classic save must have an active party and area.")
        }
        let partyTable = try classic.checkedRange(start: partyOffset, size: partyCount * actorSize, label: "Party records")
        var activePartySlot = 0xFFFF
        var slots: Set<Int> = []
        for index in stride(from: partyTable.lowerBound, to: partyTable.upperBound, by: actorSize) {
            let slot = classic.uint16(at: index + 2)
            let start = classic.uint32(at: index + 4)
            let size = classic.uint32(at: index + 8)
            let creature = try classic.checkedRange(start: start, size: size, label: "Party creature")
            guard (0..<6).contains(slot), slots.insert(slot).inserted,
                  start >= partyTable.upperBound, size >= 0x2D4, classic[creature].starts(with: "CRE V1.0".utf8) else {
                throw ConversionError("A Classic party member has an unsupported creature record.")
            }
            if classic.string(at: index + 0x18, length: 8).caseInsensitiveCompare(area) == .orderedSame {
                activePartySlot = min(activePartySlot, slot)
            }
        }

        let journalCount = classic.uint32(at: 0x4C)
        let journalOffset = classic.uint32(at: 0x50)
        let journalStart = journalCount == 0 && journalOffset == 0 ? classic.count : journalOffset
        let journal = try classic.checkedRange(start: journalStart, size: journalCount * 12, label: "Journal")
        guard journal.lowerBound >= partyTable.upperBound, journal.upperBound == classic.count else {
            throw ConversionError("The Classic journal has an unsupported layout.")
        }
        for index in stride(from: journal.lowerBound, to: journal.upperBound, by: 12) {
            guard classic.uint32(at: index) < 3_000_000, classic[index + 11] != 0x1F else {
                throw ConversionError("The Classic journal contains custom text this version cannot convert.")
            }
        }
        return (partyCount, activePartySlot, area, journal)
    }

    private static func readReferenceGame(_ template: [UInt8]) throws -> [UInt8] {
        guard template.count >= headerSize, template.hasSignature("GAMEV2.0"),
              template.string(at: 0x8C, length: 8) == "WORLDMAP",
              template[0x94..<0x9C].allSatisfy({ $0 == 0 }) else {
            throw ConversionError("Create a manual save in the main Baldur’s Gate campaign of BG:EE on your Mac and choose its folder here.")
        }
        let familiarOffset = template.uint32(at: 0x68)
        let familiarRange = try template.checkedRange(start: familiarOffset, size: familiarSize, label: "Reference familiar table")
        guard familiarOffset >= headerSize, template.uint32(at: familiarOffset + 0x48) == familiarRange.upperBound,
              template[(familiarOffset + 0x4C)..<familiarRange.upperBound].allSatisfy({ $0 == 0 }) else {
            throw ConversionError("Use a fresh BG:EE reference save before summoning a familiar.")
        }
        return Array(template[familiarRange])
    }

    private static func convertGame(_ classic: ClassicSlot, with reference: ReferenceSlot) -> [UInt8] {
        var converted = classic.game
        converted.replaceSubrange(0..<8, with: "GAMEV2.0".utf8)
        converted.setUInt16(classic.activePartySlot, at: 0x1C)
        converted.replaceSubrange(0x8C..<0x94, with: "WORLDMAP".utf8)
        if classic.journal.isEmpty { converted.setUInt32(classic.journal.lowerBound, at: 0x50) }

        for index in stride(from: classic.journal.lowerBound, to: classic.journal.upperBound, by: 12) {
            converted[index + 9] = 0xFF
            // Classic journal entries have no quest classification. Display them as journal information.
            if converted[index + 10] == 0 { converted[index + 10] = 0x04 }
            converted[index + 11] = 0xFF
        }

        let familiarOffset = converted.count
        converted.append(contentsOf: reference.familiar)
        converted.setUInt32(familiarOffset, at: 0x68)
        converted.setUInt32(converted.count, at: familiarOffset + 0x48)
        converted.setUInt32(converted.count, at: 0x6C)
        converted.setUInt32(converted.count, at: 0x78)
        return converted
    }

    private static func worldMapEntries(_ map: [UInt8]) throws -> [String: Int] {
        guard map.count >= 16, map.hasSignature("WMAPV1.0"), map.uint32(at: 8) == 1 else {
            throw ConversionError("The save has an unsupported world map format.")
        }
        let header = map.uint32(at: 12)
        guard header >= 16 else { throw ConversionError("The world map header has an invalid offset.") }
        _ = try map.checkedRange(start: header, size: 184, label: "World map header")
        let areaCount = map.uint32(at: header + 0x20)
        let areaOffset = map.uint32(at: header + 0x24)
        let linkOffset = map.uint32(at: header + 0x28)
        let linkCount = map.uint32(at: header + 0x2C)
        let areas = try map.checkedRange(start: areaOffset, size: areaCount * 240, label: "World map areas")
        _ = try map.checkedRange(start: linkOffset, size: linkCount * 216, label: "World map links")
        guard areaCount > 0, linkCount > 0, areaOffset >= header + 184, areas.upperBound <= linkOffset else {
            throw ConversionError("The world map tables have an unsupported layout.")
        }

        var positions: [String: Int] = [:]
        for index in stride(from: areas.lowerBound, to: areas.upperBound, by: 240) {
            let id = map.string(at: index, length: 8).uppercased()
            guard !id.isEmpty, positions.updateValue(index + 0x30, forKey: id) == nil else {
                throw ConversionError("The world map contains an empty or duplicate area identifier.")
            }
        }
        return positions
    }

    private static func mergeWorldMap(_ classic: ClassicSlot, into enhanced: ReferenceSlot) throws -> [UInt8] {
        var result = enhanced.worldMap
        let travelFlags = 0x0F
        for (id, position) in classic.mapEntries {
            guard let target = enhanced.mapEntries[id] else {
                throw ConversionError("The BG:EE world map is missing the Classic area \(id). Modified world maps may be incompatible.")
            }
            let updated = (enhanced.worldMap.uint32(at: target) & ~travelFlags) |
                (classic.worldMap.uint32(at: position) & travelFlags)
            result.setUInt32(updated, at: target)
        }
        return result
    }

    private static func outputContents(at folder: URL) throws -> [String] {
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw ConversionError("Choose an existing folder for the new BG:EE save slot.")
        }
        let children = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        guard !children.contains(where: { $0.caseInsensitiveCompare("BALDUR.GAM") == .orderedSame ||
            $0.caseInsensitiveCompare("BALDUR.SAV") == .orderedSame }) else {
            throw ConversionError("You selected an individual save slot. Choose its parent save folder for the output.")
        }
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            throw ConversionError("The app cannot write to this folder. Choose the BG:EE save folder or another writable folder.")
        }
        return children
    }

    private static func outputSlot(in folder: URL, namedFor source: String) throws -> URL {
        let children = try outputContents(at: folder)
        let highestID = children.compactMap { slotComponents($0)?.id }.max() ?? 0
        let id = max(highestID, 9) + 1
        guard id <= 999_999_999 else {
            throw ConversionError("The output folder has no available save slot numbers.")
        }
        let disallowed = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
        let base = slotComponents(source)?.name ?? source
        var name = base.components(separatedBy: disallowed).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.utf8.count > 120 { name.removeLast() }
        if name.isEmpty { name = "Classic Save" }
        let number = String(format: "%09d", Int32(id))
        return folder.appendingPathComponent("\(number)-Converted \(name)", isDirectory: true)
    }

    private static func slotComponents(_ name: String) -> (id: Int, name: String)? {
        let number = name.utf8.prefix(9)
        guard number.count == 9, number.allSatisfy({ (48...57).contains($0) }),
              name.utf8.dropFirst(9).first == 45,
              let id = Int(String(decoding: number, as: UTF8.self)) else { return nil }
        return (id, String(name.dropFirst(10)))
    }

    private static func install(_ files: [String: [UInt8]], at destination: URL) throws {
        let manager = FileManager.default
        let stage = destination.deletingLastPathComponent()
            .appendingPathComponent(".bg1-save-bridge-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer {
            if manager.fileExists(atPath: stage.path) { try? manager.removeItem(at: stage) }
        }
        for (name, bytes) in files {
            let file = stage.appendingPathComponent(name)
            let contents = Data(bytes)
            try contents.write(to: file, options: .withoutOverwriting)
            guard try Data(contentsOf: file) == contents else {
                throw ConversionError("The staged file \(name) could not be verified.")
            }
        }

        // Publish the complete slot atomically so a concurrent save cannot be overwritten.
        if renamex_np(stage.path, destination.path, UInt32(RENAME_EXCL)) != 0 {
            let result = errno
            if result == EEXIST {
                throw ConversionError("That save slot was created while converting. Try again to use a new slot number.")
            }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(result),
                          userInfo: [NSFilePathErrorKey: destination.path])
        }
    }
}
