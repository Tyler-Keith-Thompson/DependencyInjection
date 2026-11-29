import DependencyInjection

public final class Client: Sendable {
    public let configuration: String
    public init(configuration: String) { self.configuration = configuration }
}

extension Container {
    public static let client = Factory { (configuration: String) in Client(configuration: configuration) }
}
