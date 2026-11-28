import SwiftUI

@main
struct NovaMusicApp: App {
    @StateObject private var library = MusicLibrary()
    @StateObject private var player = MusicPlayer()

    var body: some Scene {
        WindowGroup {
            NovaRootView()
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    Task {
                        await library.importFiles([url])
                    }
                }
                .task {
                    await library.scanDocumentsDropFolder(silentIfEmpty: true)
                }
        }
    }
}
