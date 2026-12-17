import AppKit
import ArgumentParser
import Foundation
import Logging
import SwiftBaseComponents
import TributariesKit
import TributariesUI

struct Options: ParsableArguments {
    static let configuration = CommandConfiguration(
        commandName: "swift-base",
        abstract: "Serves dots, plot, timeseries/single/1, and pie/single/1, each also with a swift/ prefix, in a window per instance."
    )

    @Option(help: "The control plane's RegistryService endpoint (env TRIBUTARIES_REGISTRY).")
    var registry = env("TRIBUTARIES_REGISTRY", "localhost:5700")

    @Option(help: "Address to serve on; port 0 picks a free one (env TRIBUTARIES_LISTEN).")
    var listen = env("TRIBUTARIES_LISTEN", "[::]:0")

    @Option(help: "Host name the control plane should use to reach us (env TRIBUTARIES_ADVERTISE_HOST).")
    var advertiseHost = env("TRIBUTARIES_ADVERTISE_HOST", "localhost")

    @Option(help: "trace, debug, info, notice, warning, error, or critical (env TRIBUTARIES_LOG_LEVEL).")
    var logLevel = env("TRIBUTARIES_LOG_LEVEL", "info")
}

func env(_ name: String, _ fallback: String) -> String {
    ProcessInfo.processInfo.environment[name] ?? fallback
}

let options = Options.parseOrExit()
let level = Logger.Level(rawValue: options.logLevel.lowercased()) ?? .info
LoggingSystem.bootstrap { label in
    var handler = StreamLogHandler.standardError(label: label)
    handler.logLevel = level
    return handler
}
let logger = Logger(label: "swift-base")

let host: ComponentHost
do {
    host = try ComponentHost(
        specs: makeSwiftBaseSpecs(surfaces: WindowSurfaceHost()),
        listen: options.listen,
        advertiseHost: options.advertiseHost,
        registry: options.registry,
        logger: logger
    )
} catch {
    logger.critical("\(error)")
    exit(1)
}

/// Runs the app with no bundle: a Dock icon, a menu with Quit, and a window per
/// instance. Ctrl-C, SIGTERM, and Quit all unregister and exit cleanly.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signals: [any DispatchSourceSignal] = []
    private var stopping = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in self?.stop { exit(0) } }
            source.resume()
            signals.append(source)
        }
        Task {
            do {
                try await host.start()
            } catch {
                logger.critical("\(error)")
                exit(1)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        stop { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func stop(then finish: @escaping @MainActor () -> Void) {
        guard !stopping else { return }
        stopping = true
        Task {
            await host.stop()
            finish()
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit swift-base", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        return menu
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
