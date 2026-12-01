import DependencyInjection

public final class Client: Sendable {
    public let configuration: String
    public init(configuration: String) { self.configuration = configuration }
}

/// Holds an existential, so it can't be Hashable.
public struct Unhashable: Sendable {
    public let name: String
    public let payload: any Sendable
    public init(name: String) {
        self.name = name
        payload = name
    }
}

extension Container {
    public static let client = Factory { (configuration: String) in Client(configuration: configuration) }
    public static let unhashableClient = Factory { (parameter: Unhashable) in Client(configuration: parameter.name) }
}
