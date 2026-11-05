public struct AppListTracker: Sendable {
    private var fetchedSerial: String?

    public init() {}

    public mutating func update(serial: String?, isolation: isolated (any Actor)? = #isolation,
                                fetch: () async throws -> [AndroidApp]) async -> [AndroidApp]? {
        guard let serial else {
            fetchedSerial = nil
            return nil
        }
        guard serial != fetchedSerial, let apps = try? await fetch(), !apps.isEmpty else { return nil }
        fetchedSerial = serial
        return apps
    }
}
