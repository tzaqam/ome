import AppKit
import OmeCore
import OmeUI

@MainActor
func makeAdb() -> Adb {
    guard let exe = Adb.locate() else {
        FileHandle.standardError.write(Data("adb no encontrado. Instálalo con: brew install android-platform-tools\n".utf8))
        exit(1)
    }
    return Adb(executable: exe, runner: SystemProcessRunner())
}

@MainActor
func firstUSBDevice(_ adb: Adb) async throws -> String {
    guard let device = DevicePicker.pick(try await adb.devices()) else {
        FileHandle.standardError.write(Data("No hay un teléfono autorizado conectado por USB.\n".utf8))
        exit(1)
    }
    return device.serial
}

func serverJar() -> URL {
    resourceBundle.url(forResource: "scrcpy-server", withExtension: nil)!
}

@MainActor
func run(_ args: [String]) async throws {
    switch args.first {
    case "devices":
        let adb = makeAdb()
        for device in try await adb.devices() {
            print(device.serial, device.state, device.model ?? "-")
        }
        exit(0)
    case "dump-config" where args.count == 2:
        let adb = makeAdb()
        let serial = try await firstUSBDevice(adb)
        let options = ServerOptions(scid: ServerOptions.randomScid(), displaySize: (1920, 1080), target: .app(args[1]))
        let session = ScrcpySession(adb: adb, serial: serial, options: options, serverJar: serverJar())
        Task {
            for await state in await session.stateChanges {
                FileHandle.standardError.write(Data("estado: \(state)\n".utf8))
            }
        }
        Task {
            for await line in await session.serverLog {
                FileHandle.standardError.write(Data("\(line)\n".utf8))
            }
        }
        try await session.start()
        for await event in await session.events {
            if case let .packet(_, true, _, payload) = event {
                FileHandle.standardOutput.write(payload)
                break
            }
        }
        await session.stop()
        exit(0)
    case "apps":
        let adb = makeAdb()
        let serial = try await firstUSBDevice(adb)
        for app in try await AppList.fetch(adb: adb, serial: serial, serverJar: serverJar()) {
            print("\(app.name)\t\(app.package)")
        }
        exit(0)
    case "make-shim" where args.count == 2:
        let adb = makeAdb()
        let serial = try await firstUSBDevice(adb)
        let spec: ShimSpec
        if args[1] == "phone" {
            spec = .phoneScreen
        } else {
            let apps = try await AppList.fetch(adb: adb, serial: serial, serverJar: serverJar())
            guard let app = apps.first(where: { $0.package == args[1] }) else {
                FileHandle.standardError.write(Data("No existe la app \(args[1]).\n".utf8))
                exit(1)
            }
            spec = .app(app)
        }
        let shimExe = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent(ShimBundleBuilder.executableName)
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Ome")
        let builder = ShimBundleBuilder(shimExecutable: shimExe, serverJar: serverJar(), directory: directory,
                                        runner: SystemProcessRunner(), icons: .standard)
        print(try await builder.build(spec).path)
        exit(0)
    case "check-reconnect" where args.count == 2:
        let adb = makeAdb()
        let serial = try await firstUSBDevice(adb)
        let session = AppSupport.makeSession(adb: adb, target: .app(args[1]), serverJar: serverJar()).session
        let wanted = (width: UInt32(2400), height: UInt32(1200))
        let events = await session.events
        try await session.start()
        var sessions = 0
        var resized = false
        var reconnected = false
        let deadline = Date().addingTimeInterval(90)
        for await event in events {
            guard case let .session(width, height, _) = event else { continue }
            sessions += 1
            print("sesión \(sessions): \(width)x\(height)")
            if !resized {
                resized = true
                await session.send(.resizeDisplay(width: UInt16(wanted.width), height: UInt16(wanted.height)))
            } else if width == wanted.width, height == wanted.height, !reconnected {
                reconnected = true
                print("adb reconnect")
                _ = try? await adb.shell(serial: serial, ["true"])
                _ = try? await SystemProcessRunner().run(adb.executable, ["-s", serial, "reconnect"])
            } else if reconnected, width == wanted.width, height == wanted.height {
                print("OK: volvió con \(width)x\(height)")
                await session.stop()
                exit(0)
            }
            if Date() > deadline { break }
        }
        print("FALLO")
        await session.stop()
        exit(1)
    case "push" where args.count >= 2:
        let adb = makeAdb()
        let uploader = FileDropUploader(adb: adb) { _ in }
        await uploader.upload(args.dropFirst().map { URL(fileURLWithPath: $0) })
        exit(0)
    case "companion":
        let adb = makeAdb()
        let serial = try await firstUSBDevice(adb)
        let apk = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/companion.apk")
        let runner = SystemProcessRunner()
        let install = try await runner.run(adb.executable, ["-s", serial, "install", "-r", apk.path])
        print("install: \(install.status == 0 ? "ok" : install.stderr)")
        _ = try await adb.shell(serial: serial, ["cmd", "notification", "allow_listener",
                                                 "dev.ome.companion/dev.ome.companion.OmeNotificationListener"])
        _ = try await runner.run(adb.executable, ["-s", serial, "reverse", "tcp:27199", "tcp:27199"])
        let server = CompanionServer()
        try await server.start()
        Task {
            for await connected in await server.connections { print(connected ? "conectado" : "desconectado") }
        }
        for await message in await server.messages {
            switch message {
            case let .apps(apps):
                try? IconStore.standard.save(apps)
                print("apps: \(apps.count) (con ícono: \(apps.filter { $0.iconPNG != nil }.count))")
            case .hello:
                print(message)
                await server.send(.listApps)
            default:
                print(message)
            }
        }
        exit(0)
    case "open" where args.count >= 2:
        let adb = makeAdb()
        let serial = try await firstUSBDevice(adb)
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.mainMenu = AppSupport.makeMainMenu(appName: Brand.name)
        OpenWindows.controllers = args.dropFirst().map { name in
            let target: SessionTarget = name == "phone" ? .mainScreen : .app(name)
            _ = serial
            let (session, help) = AppSupport.makeSession(adb: adb, target: target, serverJar: serverJar())
            let uploader = FileDropUploader(adb: adb) { path in await session.send(.scanFile(path)) }
            return AppWindowController(session: session, title: name, contentSize: AppSupport.contentSize(for: target),
                                       resizesDisplay: target != .mainScreen, uploader: uploader, help: help)
        }
        OpenWindows.controllers.forEach { $0.start() }
        app.activate()
    default:
        print("uso: ome-dev devices | apps | companion | make-shim <paquete|phone> | dump-config <paquete> | open <paquete|phone> [...]")
        exit(2)
    }
}

@MainActor enum OpenWindows {
    static var controllers: [AppWindowController] = []
}

// AppKit's run loop must own the main thread; commands run as tasks on it, so nothing awaits at top level.
setvbuf(stdout, nil, _IOLBF, 0)
Task { @MainActor in
    do {
        try await run(Array(CommandLine.arguments.dropFirst()))
    } catch {
        FileHandle.standardError.write(Data("error: \(error)\n".utf8))
        exit(1)
    }
}
let appDelegate = SessionAppDelegate(quitWhenLastWindowCloses: false)
NSApplication.shared.delegate = appDelegate
NSApplication.shared.run()
