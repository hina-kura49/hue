import Foundation
import HueIconFS

// Privileged helper for Hue. It is run as root only through the standard macOS administrator prompt
// (the user types their own password into the system dialog; Hue never sees it). It can do exactly two
// things to an .app bundle in /Applications or ~/Applications: install a prepared custom icon, or remove it.
// See HelperCommand for the command syntax.
//
// `hue-helper --daemon` instead runs the optional launchd daemon (Daemon.swift, docs/privileged-helper.md).

if CommandLine.arguments.dropFirst().first == "--daemon" {
    HelperDaemon.run()
}

let homes = ((try? FileManager.default.contentsOfDirectory(atPath: "/Users")) ?? [])
    .filter { !$0.hasPrefix(".") && $0 != "Shared" }
    .map { "/Users/" + $0 }
let roots = HelperCommand.allowedRoots(homes: homes)

let commands: [HelperCommand]
do {
    commands = try HelperCommand.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    print("error -: \(error)")
    exit(2)
}

// Results go to stdout, one line per command; the exit status stays 0 so the caller always gets them.
for cmd in commands {
    if let err = HelperCommand.run(cmd, roots: roots) {
        print("error \(cmd.app): \(err)")
    } else {
        print("ok \(cmd.app)")
    }
}
