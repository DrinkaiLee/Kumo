import AppKit

ShortcutExecutor.sanitizeOwnLaunchEnvironment()
let arguments = CommandLine.arguments
Diagnostics.runIfRequested(arguments)

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(arguments.contains("--snapshot") ? .prohibited : .regular)
app.run()
