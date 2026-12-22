import Foundation
import Testing
@testable import OmeCore

@Suite struct CompanionMessageTests {
    let notification = PhoneNotification(key: "0|com.whatsapp|1|null|10123", package: "com.whatsapp", app: "WhatsApp",
                                         title: "Ana", text: "hola", postTime: 1_793_400_000_000)

    @Test func roundTripsEveryType() throws {
        let all: [CompanionMessage] = [
            .hello(version: 1, appVersion: 3),
            .notificationPosted(notification),
            .notificationRemoved(key: "k"),
            .apps([CompanionApp(package: "com.x", name: "X", isSystem: false, iconPNG: Data([1, 2, 3])),
                   CompanionApp(package: "com.y", name: "Y", isSystem: true, iconPNG: nil)]),
            .listApps,
            .sync(activeKeys: ["a", "b"]),
            .volume(level: 7, max: 15),
            .setVolume(level: 3),
            .speaker(connected: true),
            .playOn(.phone),
        ]
        for message in all {
            #expect(try CompanionMessage.decode(line: message.encodedLine()) == message)
        }
    }

    @Test func volumeWireFormat() throws {
        #expect(try CompanionMessage.decode(line: Data(#"{"type":"volume","level":0,"max":15}"#.utf8)) == .volume(level: 0, max: 15))
        #expect(String(decoding: CompanionMessage.setVolume(level: 9).encodedLine(), as: UTF8.self) == "{\"level\":9,\"type\":\"setVolume\"}\n")
    }

    @Test func soundWireFormat() throws {
        #expect(try CompanionMessage.decode(line: Data(#"{"type":"speaker","connected":true}"#.utf8)) == .speaker(connected: true))
        #expect(String(decoding: CompanionMessage.playOn(.phone).encodedLine(), as: UTF8.self) == "{\"output\":\"phone\",\"type\":\"playOn\"}\n")
    }

    @Test func decodesExactJSON() throws {
        let line = #"{"type":"notificationPosted","notification":{"key":"0|com.whatsapp|1|null|10123","package":"com.whatsapp","app":"WhatsApp","title":"Ana","text":"hola","postTime":1793400000000}}"#
        #expect(try CompanionMessage.decode(line: Data(line.utf8)) == .notificationPosted(notification))
    }

    @Test func iconIsBase64AndOptional() throws {
        let line = #"{"type":"apps","apps":[{"package":"a","name":"A","isSystem":false},{"package":"b","name":"B","isSystem":true,"icon":"AAEC"}]}"#
        #expect(try CompanionMessage.decode(line: Data(line.utf8)) == .apps([
            CompanionApp(package: "a", name: "A", isSystem: false, iconPNG: nil),
            CompanionApp(package: "b", name: "B", isSystem: true, iconPNG: Data([0, 1, 2])),
        ]))
    }

    @Test func unknownTypeThrows() {
        #expect(throws: (any Error).self) { try CompanionMessage.decode(line: Data(#"{"type":"x"}"#.utf8)) }
    }

    @Test func encodedLineEndsWithNewline() {
        #expect(CompanionMessage.listApps.encodedLine() == Data(#"{"type":"listApps"}"#.utf8) + Data([0x0a]))
    }

    @Test func decodesFullBleedIconFlag() throws {
        let line = #"{"type":"apps","apps":[{"package":"a","name":"A","isSystem":false,"icon":"AAEC","iconFullBleed":true}]}"#
        guard case let .apps(apps) = try CompanionMessage.decode(line: Data(line.utf8)) else {
            Issue.record("not apps")
            return
        }
        #expect(apps.first?.iconFullBleed == true)
    }

    @Test func decodesTheLauncherOrientation() throws {
        let line = #"{"type":"apps","apps":[{"package":"a","name":"A","isSystem":false,"orientation":1},{"package":"b","name":"B","isSystem":false}]}"#
        guard case let .apps(apps) = try CompanionMessage.decode(line: Data(line.utf8)) else {
            Issue.record("not apps")
            return
        }
        #expect(apps.map(\.orientation) == [1, nil])
    }
}
