import DiscordEditorMCPLib
import Foundation

// stdout carries JSON-RPC responses only; everything else goes to stderr.
func writeStderr(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func writeStdout(_ line: String) {
    // FileHandle writes are unbuffered: each response reaches the client immediately.
    do {
        try FileHandle.standardOutput.write(contentsOf: Data((line + "\n").utf8))
    } catch {
        writeStderr("DiscordEditorMCP: stdout closed (\(error.localizedDescription)); exiting")
        exit(0)
    }
}

let options: CommandLineOptions
do {
    options = try CommandLineOptions.parse(Array(CommandLine.arguments.dropFirst()))
} catch let error as CommandLineOptions.ParseError {
    writeStderr("DiscordEditorMCP: \(error.message)\n\n\(CommandLineOptions.usage)")
    exit(64)
}

switch options.action {
case .help:
    print(CommandLineOptions.usage)
    exit(0)
case .version:
    print("\(MCPServer.name) \(MCPServer.version)")
    exit(0)
case .serve:
    break
}

// A closed pipe must end the process quietly instead of killing it with SIGPIPE mid-write.
signal(SIGPIPE, SIG_IGN)

let libraryURL = options.resolvedLibraryURL(environment: ProcessInfo.processInfo.environment)
let server = MCPServer(context: ToolContext(libraryURL: libraryURL))
writeStderr("\(MCPServer.name) \(MCPServer.version) ready (stdio). library: \(libraryURL.path)")

while let line = readLine(strippingNewline: true) {
    if let response = server.handle(line: line) {
        writeStdout(response)
    }
}
