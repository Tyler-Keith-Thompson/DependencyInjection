import DependencyInjection

public protocol Greeter: Sendable {
    func greet() -> String
}

extension Container {
    @LazyRegister public static var greeter: SyncFactory<any Greeter>
    @LazyRegister public static var namedGreeter: ParameterizedSyncFactory<String, any Greeter>
}
