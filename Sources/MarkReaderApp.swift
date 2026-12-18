import SwiftUI

@main
struct MarkReaderApp: App {
    @State private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(library)
        }
    }
}
