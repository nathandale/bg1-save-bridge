import AppKit
import SwiftUI

struct SaveBridgeApp: App {
    var body: some Scene {
        WindowGroup("BG1 Save Bridge") {
            BridgeView()
                .frame(minWidth: 640, idealWidth: 690, minHeight: 520, idealHeight: 548)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

private extension SaveFolderRole {
    var label: String {
        switch self {
        case .classic: return "1. Choose your Windows Classic save"
        case .reference: return "2. Create a fresh BG:EE save on your Mac"
        case .output: return "3. Confirm the output folder"
        }
    }

    var hint: String {
        switch self {
        case .classic: return "Copy the numbered save folder from Windows to your Mac, with all its files."
        case .reference: return "Click Choose for instructions. This save gives the converter a Mac BG:EE reference."
        case .output: return "Use the Mac BG:EE save folder to see the converted slot in Load Game."
        }
    }

    var pickerHint: String {
        switch self {
        case .classic: return "Select the numbered folder containing BALDUR.GAM, BALDUR.SAV, and WORLDMAP.WMP."
        case .reference: return "Select the numbered folder for the manual save you just made in BG:EE on your Mac."
        case .output: return "Select the BG:EE save folder that contains the numbered slots, or choose a folder for manual installation."
        }
    }

    var icon: String {
        switch self {
        case .classic: return "archivebox"
        case .reference: return "doc.text"
        case .output: return "folder"
        }
    }
}

struct BridgeView: View {
    @State private var folders: [SaveFolderRole: URL] = [:]
    @State private var checks: [SaveFolderRole: FolderCheck] = [:]
    @State private var outputChosenManually = false
    @State private var feedback: Feedback?
    @State private var converting = false

    private let background = Color(red: 0.094, green: 0.111, blue: 0.115)
    private let panel = Color(red: 0.119, green: 0.137, blue: 0.137)
    private let divider = Color(red: 0.234, green: 0.266, blue: 0.252)
    private let ink = Color(red: 0.959, green: 0.925, blue: 0.853)
    private let muted = Color(red: 0.698, green: 0.713, blue: 0.662)
    private let gold = Color(red: 0.907, green: 0.758, blue: 0.502)
    private let errorColor = Color(red: 1.0, green: 0.695, blue: 0.630)
    private let verifiedColor = Color(red: 0.699, green: 0.827, blue: 0.664)

    private enum FolderCheck {
        case checking
        case passed(String)
        case failed(String)

        var passed: Bool {
            if case .passed = self { return true }
            return false
        }
    }

    private enum Feedback {
        case completed(SaveConverter.Result)
        case failed(String)
    }

    private var checkingFolders: Bool {
        checks.values.contains { status in
            if case .checking = status { return true }
            return false
        }
    }

    private var canConvert: Bool {
        !converting && SaveFolderRole.allCases.allSatisfy { checks[$0]?.passed == true }
    }

    private static var defaultSaveFolders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let gameFolder = "Baldur's Gate - Enhanced Edition/save"
        return [
            home.appendingPathComponent("Documents/\(gameFolder)", isDirectory: true),
            home.appendingPathComponent(
                "Library/Containers/com.beamdog.baldursgateenhancededition/Data/Documents/\(gameFolder)",
                isDirectory: true
            )
        ].filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                heading

                VStack(spacing: 0) {
                    folderRow(.classic)
                    Divider().overlay(divider)
                    folderRow(.reference)
                    Divider().overlay(divider)
                    folderRow(.output)
                }
                .background(panel, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(divider, lineWidth: 1)
                }

                VStack(alignment: .leading, spacing: 12) {
                    actions
                    feedbackView
                }
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 36)
            .padding(.vertical, 27)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(background)
        .preferredColorScheme(.dark)
        .tint(gold)
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: 17) {
            RoundedRectangle(cornerRadius: 2)
                .fill(gold)
                .frame(width: 3, height: 63)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("BG1 Save Bridge")
                    .font(.custom("Baskerville", size: 39, relativeTo: .largeTitle))
                    .foregroundColor(ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Windows BG1 Classic saves → Baldur’s Gate: Enhanced Edition on Mac")
                    .font(.system(size: 13))
                    .foregroundColor(muted)
            }
            Spacer(minLength: 0)
        }
    }

    private func folderRow(_ role: SaveFolderRole) -> some View {
        HStack(spacing: 13) {
            Image(systemName: role.icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(gold)
                .frame(width: 31, height: 31)
                .background(gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(role.label)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(ink)
                if let folder = folders[role] {
                    Text((folder.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 12))
                        .foregroundColor(muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(folder.path)
                } else {
                    Text(role.hint)
                        .font(.system(size: 12))
                        .foregroundColor(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                folderCheck(for: role)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(folders[role] == nil ? "Choose…" : "Change…") { choose(role) }
                .buttonStyle(BridgeButtonStyle(color: gold, prominent: false))
                .accessibilityLabel("\(folders[role] == nil ? "Choose" : "Change") \(role.label)")
                .disabled(converting || checkingFolders)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
    }

    @ViewBuilder private func folderCheck(for role: SaveFolderRole) -> some View {
        switch checks[role] {
        case .checking:
            Text("Checking folder…").foregroundColor(muted).font(.system(size: 12))
        case .passed(let message):
            Label(message, systemImage: "checkmark.circle").foregroundColor(verifiedColor).font(.system(size: 12))
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundColor(errorColor)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        case nil:
            EmptyView()
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Text("Creates a new save slot and keeps both input saves intact.")
                .font(.system(size: 12))
                .foregroundColor(muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if converting {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Converting")
            }
            Button(converting ? "Converting…" : "Convert Save") { convert() }
                .buttonStyle(BridgeButtonStyle(color: gold, prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!canConvert)
        }
    }

    @ViewBuilder private var feedbackView: some View {
        switch feedback {
        case .completed(let result):
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    Label(result.displayName, systemImage: "checkmark.circle.fill")
                        .foregroundColor(gold)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([result.slot])
                    }
                    .buttonStyle(BridgeButtonStyle(color: gold, prominent: false))
                }
                Text("\(result.partyCount) party members · \(result.journalCount) journal entries · \(result.areaCount) saved areas · \(result.storeCount) stores")
                    .foregroundColor(ink)
                    .font(.system(size: 12))
                Text("Load the converted slot in BG:EE. Save to a new slot and reload it before continuing.")
                    .foregroundColor(muted)
                    .font(.system(size: 12))
            }
            .padding(13)
            .background(panel, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .contain)
        case .failed(let error):
            Label(error, systemImage: "exclamationmark.circle")
                .font(.system(size: 13))
                .foregroundColor(errorColor)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case nil:
            EmptyView()
        }
    }

    private func choose(_ role: SaveFolderRole) {
        if role == .reference && !confirmReferenceSave() { return }
        let picker = NSOpenPanel()
        picker.title = role.label
        picker.message = role.pickerHint
        picker.prompt = "Choose Folder"
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        switch role {
        case .classic: picker.directoryURL = folders[role]?.deletingLastPathComponent()
        case .reference: picker.directoryURL = folders[role]?.deletingLastPathComponent() ?? Self.defaultSaveFolders.first
        case .output: picker.directoryURL = folders[role] ?? Self.defaultSaveFolders.first
        }
        guard picker.runModal() == .OK, let selected = picker.url else { return }

        if role == .output { outputChosenManually = true }
        feedback = nil
        check(selected, for: role)
    }

    private func confirmReferenceSave() -> Bool {
        let prompt = NSAlert()
        prompt.messageText = "Create a fresh BG:EE save on your Mac"
        prompt.informativeText = """
        1. Open Baldur’s Gate: Enhanced Edition on your Mac.
        2. Choose Baldur’s Gate and start a new single-player game. You can use a built-in character.
        3. When you reach Candlekeep and can move your character, open Options → Save Game. Make a new manual save named Bridge Reference.
        4. Come back here and choose the numbered folder ending in Bridge Reference inside your BG:EE save folder.

        Have you made that manual save?
        """
        prompt.addButton(withTitle: "Yes, Choose Save Folder…")
        prompt.addButton(withTitle: "Back").keyEquivalent = "\u{1b}"
        return prompt.runModal() == .alertFirstButtonReturn
    }

    private func check(_ folder: URL, for role: SaveFolderRole) {
        folders[role] = folder
        checks[role] = .checking
        DispatchQueue.global(qos: .userInitiated).async {
            let result: FolderCheck
            do {
                result = .passed(try SaveConverter.checkFolder(folder, for: role))
            } catch {
                result = .failed(error.localizedDescription)
            }
            DispatchQueue.main.async {
                checks[role] = result
                if role == .reference, result.passed, !outputChosenManually {
                    check(folder.deletingLastPathComponent(), for: .output)
                }
            }
        }
    }

    private func convert() {
        guard canConvert, let classic = folders[.classic], let template = folders[.reference],
              let output = folders[.output] else {
            return
        }
        converting = true
        feedback = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Feedback
            do {
                result = .completed(try SaveConverter.convert(classic: classic, template: template, output: output))
            } catch {
                result = .failed(error.localizedDescription)
            }
            DispatchQueue.main.async {
                feedback = result
                converting = false
            }
        }
    }
}

private struct BridgeButtonStyle: ButtonStyle {
    let color: Color
    let prominent: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, prominent ? 16 : 11)
            .padding(.vertical, prominent ? 9 : 7)
            .foregroundColor(prominent ? Color(red: 0.15, green: 0.12, blue: 0.08) : color)
            .background(prominent ? color : color.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(prominent ? 0 : 0.35), lineWidth: 1)
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.52)
    }
}
