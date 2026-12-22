import Foundation
import Testing
@testable import OmeCore

@Suite(.inSpanish) struct CompanionInstallerTests {
    let exe = URL(fileURLWithPath: "/opt/homebrew/bin/adb")
    let apk = URL(fileURLWithPath: "/tmp/companion.apk")

    func installer(_ runner: FakeRunner, bundled: Int = 3) -> CompanionInstaller {
        CompanionInstaller(adb: Adb(executable: exe, runner: runner), apk: apk, bundledVersion: bundled)
    }

    func commands(_ runner: FakeRunner) -> [String] {
        runner.calls.map { $0.dropFirst(2).joined(separator: " ") }
    }

    @Test func installsWhenMissing() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "Unable to find package: dev.ome.companion", stderr: "")
        #expect(await installer(runner).ensure(serial: "R58") == .ready)
        #expect(commands(runner) == [
            "shell dumpsys package dev.ome.companion",
            "install -r /tmp/companion.apk",
            "shell cmd notification allow_listener dev.ome.companion/dev.ome.companion.OmeNotificationListener",
            "reverse tcp:27199 tcp:27199",
        ])
    }

    @Test func skipsInstallWhenUpToDate() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "    versionCode=3 minSdk=31 targetSdk=36\n", stderr: "")
        #expect(await installer(runner).ensure(serial: "R58") == .ready)
        #expect(!commands(runner).contains { $0.hasPrefix("install") })
    }

    @Test func announcesOnlyARealInstall() async {
        let runner = FakeRunner()
        let announced = InstallCount()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "    versionCode=3 minSdk=31 targetSdk=36\n", stderr: "")
        _ = await installer(runner).ensure(serial: "R58") { announced.add() }
        #expect(announced.value == 0)
        runner.results["shell"] = ProcessResult(status: 0, stdout: "Unable to find package: dev.ome.companion", stderr: "")
        _ = await installer(runner).ensure(serial: "R58") { announced.add() }
        #expect(announced.value == 1)
    }

    @Test func upgradesWhenOlder() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "    versionCode=2 minSdk=31 targetSdk=36\n", stderr: "")
        _ = await installer(runner).ensure(serial: "R58")
        #expect(commands(runner).contains("install -r /tmp/companion.apk"))
    }

    @Test func installFailureCarriesThePhonesCode() async {
        let runner = FakeRunner()
        runner.results["install"] = ProcessResult(status: 1, stdout: "",
                                                  stderr: "Failure [INSTALL_FAILED_USER_RESTRICTED: Install canceled by user]")
        #expect(await installer(runner).ensure(serial: "R58")
            == .failed(reason: "No se pudo instalar la app de apoyo", code: "INSTALL_FAILED_USER_RESTRICTED"))
    }

    @Test(arguments: [
        "Exception occurred while executing 'install':\nandroid.os.ParcelableException: java.io.IOException: Requested internal only, but not enough space",
        "Failure [INSTALL_FAILED_INSUFFICIENT_STORAGE]",
    ])
    func installFailureNamesAFullPhone(stderr: String) async {
        let runner = FakeRunner()
        runner.results["install"] = ProcessResult(status: 1, stdout: "", stderr: stderr)
        guard case let .failed(reason, _) = await installer(runner).ensure(serial: "R58") else {
            Issue.record("expected a failure")
            return
        }
        #expect(reason == "El teléfono no tiene espacio")
    }

    @Test func linkFailureIsNotAnInstallFailure() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "    versionCode=3 minSdk=31\n", stderr: "")
        runner.results["reverse"] = ProcessResult(status: 1, stdout: "", stderr: "error: device offline")
        #expect(await installer(runner).ensure(serial: "R58")
            == .failed(reason: "No se pudo conectar con la app de apoyo", code: nil))
    }

    @Test func installFailureCodeIsExtracted() {
        #expect(CompanionInstaller.failureCode(fromStderr: "adb: failed to install x.apk: Failure [INSTALL_FAILED_USER_RESTRICTED: Install canceled by user]") == "INSTALL_FAILED_USER_RESTRICTED")
        #expect(CompanionInstaller.failureCode(fromStderr: "Failure [INSTALL_PARSE_FAILED_NO_CERTIFICATES]") == "INSTALL_PARSE_FAILED_NO_CERTIFICATES")
        #expect(CompanionInstaller.failureCode(fromStderr: "error: device offline") == nil)
    }

    @Test func parsesVersionCode() {
        #expect(CompanionInstaller.installedVersion(fromDumpsys: "    versionCode=3 minSdk=31 targetSdk=36") == 3)
        #expect(CompanionInstaller.installedVersion(fromDumpsys: "Unable to find package") == nil)
    }

    @Test func keepsOldVersionWorkingWhenUpgradeFails() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "    versionCode=2 minSdk=31\n", stderr: "")
        runner.results["install"] = ProcessResult(status: 1, stdout: "", stderr: "INSTALL_FAILED_USER_RESTRICTED")
        #expect(await installer(runner).ensure(serial: "R58") == .ready)
        #expect(commands(runner).contains("reverse tcp:27199 tcp:27199"))
    }

    @Test func reinstallsWhenSigningKeyChanged() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "    versionCode=2 minSdk=31\n", stderr: "")
        runner.results["install"] = ProcessResult(status: 1, stdout: "",
                                                  stderr: "Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match]")
        _ = await installer(runner).ensure(serial: "R58")
        let sent = commands(runner)
        #expect(sent.firstIndex(of: "uninstall dev.ome.companion").map { $0 > sent.firstIndex(of: "install -r /tmp/companion.apk")! } == true)
        #expect(sent.filter { $0 == "install -r /tmp/companion.apk" }.count == 2)
    }
}

private final class InstallCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
