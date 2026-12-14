import Darwin
import Foundation

let arguments = CommandLine.arguments
if arguments.count > 1 && arguments[1] == "--convert" {
    guard arguments.count == 5 else {
        fputs("Usage: BG1SaveBridge --convert CLASSIC_SLOT EE_REFERENCE_SLOT OUTPUT_FOLDER\n", stderr)
        exit(2)
    }

    do {
        let result = try SaveConverter.convert(
            classic: URL(fileURLWithPath: arguments[2], isDirectory: true),
            template: URL(fileURLWithPath: arguments[3], isDirectory: true),
            output: URL(fileURLWithPath: arguments[4], isDirectory: true)
        )
        print(result.slot.path)
        print("\(result.partyCount) party members, \(result.journalCount) journal entries, \(result.areaCount) saved areas, \(result.storeCount) stores.")
    } catch {
        fputs("Conversion failed. \(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else if arguments.count > 1 && arguments[1] == "--check" {
    guard arguments.count == 4, let role = SaveFolderRole(rawValue: arguments[2]) else {
        fputs("Usage: BG1SaveBridge --check classic|reference|output FOLDER\n", stderr)
        exit(2)
    }
    do {
        let folder = URL(fileURLWithPath: arguments[3], isDirectory: true)
        print(try SaveConverter.checkFolder(folder, for: role))
    } catch {
        fputs("Folder check failed. \(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else {
    SaveBridgeApp.main()
}
