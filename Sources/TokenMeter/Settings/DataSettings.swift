import AppKit
import TokenMeterKit
import SwiftUI

/// Réglages > Données (P-015, P-016, P-026): where the database is, its
/// backups (make one now, put one back), Compteur's history, and « Tout
/// effacer ». Restoring and erasing ask first, and Cancel is the default.
struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @State private var backups: [(file: BackupFile, responses: Int?)] = []
    @State private var chosenBackup: String?
    @State private var imports: [ImportRecord] = []
    @State private var busy = false
    @State private var backupMessage: String?
    @State private var importMessage: [String] = []
    @State private var eraseMessage: String?

    var body: some View {
        Section {
            LabeledContent("Location") {
                Text(PathText.short(Store.url.deletingLastPathComponent().path))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            LabeledContent("Size") {
                Text(Formats.bytes(model.databaseSize)).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Store.url]) }
                    .help(String(localized: "Show the database’s folder in the Finder", comment: "Help"))
            }
        } header: {
            Text("Database")
        }

        Section {
            if backups.isEmpty {
                Text("No backup yet: Token Meter makes one each day.")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Backup", selection: $chosenBackup) {
                    ForEach(backups, id: \.file.url.path) { item in
                        Text(Self.backupName(item)).tag(Optional(item.file.url.path))
                            .selectionDisabled(item.responses == nil)
                    }
                }
            }
            HStack {
                if let backupMessage {
                    Text(backupMessage).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Back Up Now") { Task { await backUp() } }
                    .disabled(busy)
                    .help(String(localized: "Make today’s backup again with the figures of now", comment: "Help"))
                Button("Restore…") { Task { await restore() } }
                    .disabled(busy || chosenBackup == nil)
                    .help(String(localized: "Put the chosen backup in place of the database", comment: "Help"))
            }
        } header: {
            Text("Backups")
        } footer: {
            Text("Token Meter keeps a copy of the database each day, the last seven. Restoring keeps a copy of the database as it was, to undo it.")
        }

        if let source = Store.compteurSource {
            Section {
                ForEach(importMessage, id: \.self) { Text($0) }
                if importMessage.isEmpty, let last = imports.first {
                    Text(Self.importedText(last)).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Import Compteur History") { Task { await importCompteur(source) } }
                        .disabled(busy)
                        .help(String(localized: "Add the days Compteur kept and the logs no longer have", comment: "Help"))
                }
            } header: {
                Text("Compteur")
            } footer: {
                Text("Compteur’s database is only read. A response already counted is never counted twice.")
            }
        }

        Section {
            if let eraseMessage {
                Text(eraseMessage).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Erase All Data…", role: .destructive) { Task { await erase() } }
                    .disabled(busy)
                    .help(String(localized: "Erase the database, its backups and the prices set by hand", comment: "Help"))
            }
        } footer: {
            Text("Erases what Token Meter keeps, then reads the logs left on this Mac again. The agents’ logs are never touched.")
        }
        .task { await load() }
    }

    private func load() async {
        let engine = model.engine
        backups = await Task.detached { engine.backupDetails() }.value
        if chosenBackup == nil || !backups.contains(where: { $0.file.url.path == chosenBackup }) {
            chosenBackup = backups.first { $0.responses != nil }?.file.url.path
        }
        imports = (try? await model.engine.imports()) ?? []
    }

    // MARK: Actions

    private func backUp() async {
        busy = true
        defer { busy = false }
        do {
            backupMessage = try await model.backUpNow() == nil
                ? String(localized: "No copy: the database holds far fewer responses than the last backup, which is kept.", comment: "After Back Up Now")
                : String(localized: "Backup made.", comment: "After Back Up Now")
        } catch {
            backupMessage = String(localized: "Unable to make the backup.", comment: "After Back Up Now")
        }
        await load()
    }

    private func restore() async {
        guard let path = chosenBackup, let item = backups.first(where: { $0.file.url.path == path }) else { return }
        guard await Confirm.ask(Self.restoreAlert(item)) else { return }
        busy = true
        defer { busy = false }
        do {
            try await model.restore(item.file.url)
            backupMessage = String(localized: "\(Self.backupName(item)) is in place.", comment: "After a restore; the hole is a backup's name")
        } catch {
            backupMessage = String(localized: "Unable to restore this backup. The database stays as it was.", comment: "After a failed restore")
        }
        await load()
    }

    private func importCompteur(_ source: URL) async {
        busy = true
        defer { busy = false }
        do {
            importMessage = try await model.importCompteur(from: source).sentences()
        } catch {
            importMessage = [String(localized: "Unable to read Compteur’s database. Nothing was added.", comment: "After a failed import")]
        }
        await load()
    }

    private func erase() async {
        guard let preview = try? await model.erasePreview() else { return }
        guard await Confirm.ask(Self.eraseAlert(preview)) else { return }
        busy = true
        defer { busy = false }
        do {
            try await model.eraseEverything()
            eraseMessage = String(localized: "Everything was erased. Token Meter is reading the logs of this Mac.", comment: "After Erase All Data")
            backupMessage = nil
            importMessage = []
        } catch {
            eraseMessage = Self.eraseFailure(error)
        }
        await load()
    }

    // MARK: Words

    /// « 27 déc. 2026, 84 118 réponses », « Avant la dernière restauration », « Abîmée ».
    static func backupName(_ item: (file: BackupFile, responses: Int?)) -> String {
        let name: String
        switch item.file.kind {
        case .daily(let day):
            name = Formats.shortDate(day)
        case .beforeFormat(let n):
            name = String(localized: "Before format \(n)", comment: "A backup made before the database changed format")
        case .beforeRestore:
            let date = (try? FileManager.default.attributesOfItem(atPath: item.file.url.path)[.modificationDate] as? Date) ?? .now
            name = String(localized: "Before a restore, \(Formats.dateAndTime(date))", comment: "A backup made just before a restore")
        }
        guard let responses = item.responses else {
            return String(localized: "\(name), damaged", comment: "A backup that cannot be used")
        }
        return name + Formats.separator + Formats.responses(responses)
    }

    static func importedText(_ record: ImportRecord) -> String {
        String(localized: "Imported on \(Formats.shortDate(DayKey(record.at))): \(record.added) responses added.",
               comment: "Settings > Data: the last import of Compteur")
    }

    /// What « Tout effacer » says when it fails: nothing erased, or the file
    /// that stopped it (the next launch tries again, and says so).
    static func eraseFailure(_ error: Error) -> String {
        guard case DataControlError.eraseIncomplete(let left) = error, let first = left.first else {
            return String(localized: "Unable to erase: nothing was erased. Check that the disk has free space, then try again.", comment: "After an erase that could not start")
        }
        let name = (first as NSString).lastPathComponent
        return String(localized: "Unable to erase everything: “\(name)” cannot be deleted. Token Meter tries again at each launch and says so until it can.", comment: "After a failed erase; the hole is a file name")
    }

    static func restoreAlert(_ item: (file: BackupFile, responses: Int?)) -> NSAlert {
        Confirm.alert(
            title: String(localized: "Restore the backup “\(backupName(item))”?", comment: "Confirmation of a restore"),
            message: String(localized: "Token Meter first keeps a copy of the database as it is now, named “Before a restore” with the date and time: restoring it brings it back. Then it reads the logs again, so the days they still hold come back too.", comment: "Confirmation of a restore"),
            action: String(localized: "Restore", comment: "Button of the restore confirmation"))
    }

    static func eraseAlert(_ preview: ErasePreview) -> NSAlert {
        let lost = preview.lostDays > 0
            ? String(localized: "\(preview.lostDays) days will be lost for good: the agents have already deleted their logs.", comment: "Confirmation of Erase All Data")
            : String(localized: "Nothing will be lost for good: every response is still in the agents’ logs.", comment: "Confirmation of Erase All Data")
        let what = String(localized: "The database, its \(preview.backups) backups and the prices set by hand are erased, then Token Meter reads the logs left on this Mac again. The agents’ logs are never touched.", comment: "Confirmation of Erase All Data")
        return Confirm.alert(title: String(localized: "Erase All of Token Meter’s Data?", comment: "Confirmation of Erase All Data"),
                             message: lost + "\n\n" + what,
                             action: String(localized: "Erase All Data", comment: "Button of the erase confirmation"),
                             destructive: true)
    }
}

/// A confirmation before an action that changes the data: Cancel is the
/// default button (Return), the action only a click. Shown on the Settings
/// window. `shown` lets the snapshots capture it.
@MainActor
enum Confirm {
    static var shown: NSAlert?

    static func alert(title: String, message: String, action: String, destructive: Bool = false) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = destructive ? .critical : .warning
        alert.messageText = title
        alert.informativeText = message
        let cancel = alert.addButton(withTitle: String(localized: "Cancel", comment: "Button"))
        cancel.keyEquivalent = "\r"
        let act = alert.addButton(withTitle: action)
        act.keyEquivalent = ""
        act.hasDestructiveAction = destructive
        return alert
    }

    /// True when the person clicked the action.
    static func ask(_ alert: NSAlert) async -> Bool {
        let window = NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && !$0.isSheet && $0.level == .normal }
        shown = alert
        // Escape cancels too. The system gives Escape to a button titled Cancel
        // only when it has no other key; ours has Return. Both keys, sent to
        // the alert, click Cancel: never the action.
        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window, isCancelKey(event) else { return event }
            alert.buttons.first?.performClick(nil)
            return nil
        }
        defer {
            shown = nil
            if let keys { NSEvent.removeMonitor(keys) }
        }
        guard let window else { return alert.runModal() == .alertSecondButtonReturn }
        return await withCheckedContinuation { done in
            alert.beginSheetModal(for: window) { response in done.resume(returning: response == .alertSecondButtonReturn) }
        }
    }

    /// Escape, Return or Enter, without a modifier.
    static func isCancelKey(_ event: NSEvent) -> Bool {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        return plain && [53, 36, 76].contains(event.keyCode)
    }
}
