import Foundation
import Testing
@testable import OmeCore

@Suite(.inSpanish) struct ShimBundleBuilderTests {
    let dir: URL
    let exe: URL
    let jar: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("shims-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        exe = dir.appendingPathComponent("OmeShim-src")
        jar = dir.appendingPathComponent("scrcpy-server-src")
        try Data("#!/bin/sh\necho v1\n".utf8).write(to: exe)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        try Data("jar".utf8).write(to: jar)
    }

    var icons: IconStore { IconStore(directory: dir.appendingPathComponent("icons")) }

    func builder() -> ShimBundleBuilder {
        ShimBundleBuilder(shimExecutable: exe, serverJar: jar, directory: dir.appendingPathComponent("Apps"),
                          runner: SystemProcessRunner(), icons: icons)
    }

    let chrome = ShimSpec.app(AndroidApp(name: "Chrome", package: "com.android.chrome", isSystem: true))

    @Test func buildsBundleLayout() async throws {
        let url = try await builder().build(chrome)
        #expect(url.lastPathComponent == "Chrome.app")
        let contents = url.appendingPathComponent("Contents")
        let fm = FileManager.default
        #expect(fm.isExecutableFile(atPath: contents.appendingPathComponent("MacOS/OmeShim").path))
        #expect(fm.fileExists(atPath: contents.appendingPathComponent("Resources/scrcpy-server").path))
        #expect(fm.fileExists(atPath: contents.appendingPathComponent("Resources/AppIcon.icns").path))
        let plist = try #require(NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")))
        #expect(plist["CFBundleIdentifier"] as? String == "dev.ome.app.com.android.chrome")
        #expect(plist["CFBundleName"] as? String == "Chrome")
        #expect(plist["CFBundleDisplayName"] as? String == "Chrome")
        #expect(plist["CFBundleExecutable"] as? String == "OmeShim")
        #expect(plist["CFBundlePackageType"] as? String == "APPL")
        #expect(plist["CFBundleIconFile"] as? String == "AppIcon")
        #expect(plist["LSMinimumSystemVersion"] as? String == "14.0")
        #expect(plist["OmeTarget"] as? String == "com.android.chrome")
        #expect(plist["CFBundleLocalizations"] as? [String] == ["en", "es"])
    }

    @Test func filesIsItsOwnAppAndSurvivesAnUpdate() async throws {
        let b = builder()
        let url = try await b.build(.files)
        #expect(url.lastPathComponent == "Archivos.app")
        let plist = try #require(NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")))
        #expect(plist["OmeTarget"] as? String == "files")
        #expect(plist["CFBundleIdentifier"] as? String == "dev.ome.files")
        #expect(!b.needsBuild(.files))
        try Data("#!/bin/sh\necho v2\n".utf8).write(to: exe)
        let rebuilt = try await b.refreshInstalled()
        #expect(rebuilt.map(\.lastPathComponent) == ["Archivos.app"])
        let after = try #require(NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")))
        #expect(after["OmeTarget"] as? String == "files")
    }

    @Test func phoneAndFilesFollowTheLanguageOfTheMac() async throws {
        let b = builder()
        let apps = dir.appendingPathComponent("Apps")
        _ = try await b.build(.files)
        _ = try await b.build(.phoneScreen)
        _ = try await b.build(chrome)
        try await Language.$current.withValue(.english) {
            let rebuilt = try await b.refreshInstalled()
            #expect(Set(rebuilt.map(\.lastPathComponent)) == ["Files.app", "Phone.app"])
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: apps.path).filter { $0.hasSuffix(".app") }
        #expect(Set(names) == ["Files.app", "Phone.app", "Chrome.app"])
    }

    @Test func signsAdHoc() async throws {
        let url = try await builder().build(chrome)
        let result = try await SystemProcessRunner().run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", url.path])
        #expect(result.status == 0)
    }

    @Test func fileNameSanitized() {
        let spec = ShimSpec.app(AndroidApp(name: "A/B: Test", package: "com.x", isSystem: false))
        #expect(builder().bundleURL(for: spec).lastPathComponent == "A-B- Test.app")
    }

    @Test func rebuildsWhenExecutableChanges() async throws {
        let b = builder()
        #expect(b.needsBuild(chrome))
        _ = try await b.build(chrome)
        #expect(!b.needsBuild(chrome))
        try Data("#!/bin/sh\necho v2\n".utf8).write(to: exe)
        #expect(b.needsBuild(chrome))
    }

    @Test func phoneScreenSpec() async throws {
        #expect(ShimSpec.phoneScreen.bundleIdentifier == "dev.ome.phone")
        #expect(ShimSpec.phoneScreen.target == .mainScreen)
        let url = try await builder().build(.phoneScreen)
        let plist = try #require(NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")))
        #expect(plist["OmeTarget"] as? String == "phone")
        #expect((plist["OmeIconHash"] as? String ?? "").hasPrefix("symbol"))
    }

    @Test func refreshRebuildsOutdatedShims() async throws {
        let b = builder()
        _ = try await b.build(chrome)
        _ = try await b.build(.phoneScreen)
        try Data("#!/bin/sh\necho v2\n".utf8).write(to: exe)
        #expect(b.needsBuild(chrome))
        let rebuilt = try await b.refreshInstalled()
        #expect(rebuilt.count == 2)
        #expect(!b.needsBuild(chrome))
        #expect(!b.needsBuild(.phoneScreen))
        #expect(try await b.refreshInstalled().isEmpty)
    }

    @Test func usesRealIconWhenAvailable() async throws {
        let letter = try await builder().build(chrome)
        let letterIcns = try Data(contentsOf: letter.appendingPathComponent("Contents/Resources/AppIcon.icns"))
        try icons.save([CompanionApp(package: "com.android.chrome", name: "Chrome", isSystem: true, iconPNG: samplePNG())])
        let real = try await builder().build(chrome)
        let realIcns = try Data(contentsOf: real.appendingPathComponent("Contents/Resources/AppIcon.icns"))
        #expect(realIcns != letterIcns)
        let plist = try #require(NSDictionary(contentsOf: real.appendingPathComponent("Contents/Info.plist")))
        #expect(!(plist["OmeIconHash"] as? String ?? "letter").hasPrefix("letter"))
    }

    @Test func rebuildsWhenIconArrives() async throws {
        let b = builder()
        _ = try await b.build(chrome)
        #expect(!b.needsBuild(chrome))
        try icons.save([CompanionApp(package: "com.android.chrome", name: "Chrome", isSystem: true, iconPNG: samplePNG())])
        #expect(b.needsBuild(chrome))
    }

    @Test func rebuildsWhenTheShapeArrivesAndStoresIt() async throws {
        let b = builder()
        _ = try await b.build(chrome)
        try icons.save([CompanionApp(package: "com.android.chrome", name: "Chrome", isSystem: true, iconPNG: nil,
                                     orientation: 1)])
        #expect(b.needsBuild(chrome))
        let url = try await b.build(chrome)
        let plist = try #require(NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")))
        #expect(plist["OmeShape"] as? String == "portrait")
        #expect(!b.needsBuild(chrome))
    }

    @Test func removeDeletesTheBundle() async throws {
        let b = builder()
        let url = try await b.build(chrome)
        try b.remove(chrome)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try b.remove(chrome)
    }
}
