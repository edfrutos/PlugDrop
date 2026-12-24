import SwiftUI

@main
struct PlugDropApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("PlugDrop", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuevo sitio…") { model.editing = Site() }
                    .keyboardShortcut("n")
            }
        }
    }
}
