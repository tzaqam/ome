public protocol StreamSession: Actor {
    var events: AsyncStream<StreamEvent> { get }
    var stateChanges: AsyncStream<ScrcpySession.State> { get }
    func start() async throws
    func send(_ message: ControlMessage) async
    func stop() async
}

extension ScrcpySession: StreamSession {}
