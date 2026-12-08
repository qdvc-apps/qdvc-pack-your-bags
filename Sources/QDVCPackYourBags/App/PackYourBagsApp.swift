import PackYourBagsCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// `.packyourbags` trip files: JSON. Declared in Info.plist (UTExportedTypeDeclarations).
    static let packYourBagsTrip = UTType(exportedAs: "qdvc.packyourbags.trip", conformingTo: .json)
}

/// One trip per file. A value type, so SwiftUI tracks edits through the binding and gives
/// undo for free. (`FileDocument` is deprecated in the macOS 27 SDK in favour of `Document`,
/// but that needs macOS 27; this app supports macOS 15.)
struct TripDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.packYourBagsTrip] }

    var trip: Trip

    init(trip: Trip = Trip(name: "New Trip")) {
        self.trip = trip
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        trip = try TripCodec.decode(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try TripCodec.encode(trip))
    }
}

@main
struct PackYourBagsApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: TripDocument()) { file in
            TripWindow(document: file.$document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1320, height: 820)
        .commands { ViewCommands() }
    }
}
