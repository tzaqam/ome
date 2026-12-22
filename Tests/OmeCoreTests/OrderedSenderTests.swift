import Testing
@testable import OmeCore

private actor Recorder {
    var seen: [Int] = []

    func record(_ value: Int) async {
        if value % 3 == 0 { try? await Task.sleep(for: .milliseconds(2)) }
        seen.append(value)
    }
}

@Suite struct OrderedSenderTests {
    @Test func deliversInCallOrder() async {
        let recorder = Recorder()
        let sender = OrderedSender<Int> { await recorder.record($0) }
        for value in 0..<200 { sender.send(value) }
        await sender.drain()
        #expect(await recorder.seen == Array(0..<200))
    }

    @Test func nothingIsSentAfterFinish() async {
        let recorder = Recorder()
        let sender = OrderedSender<Int> { await recorder.record($0) }
        sender.send(1)
        await sender.drain()
        sender.finish()
        sender.send(2)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(await recorder.seen == [1])
    }
}
