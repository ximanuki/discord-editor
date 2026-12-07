import AppKit

@main
@MainActor
enum DiscordEditorMain {
    static func main() {
        let options = LaunchOptions.parse(CommandLine.arguments)

        // `--render-icon <path.png> <size>`: used by scripts/build-app.sh to generate AppIcon.icns.
        if let (url, size) = options.renderIcon {
            do {
                try IconRenderer.writePNG(to: url, size: size)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("icon render failed: \(error)\n".utf8))
                exit(1)
            }
        }

        let app = NSApplication.shared
        let delegate = AppDelegate(options: options)
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
