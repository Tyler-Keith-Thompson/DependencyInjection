// DI-16 spike: ModuleA declares the dependencies behind protocols and can't build them.
import DependencyInjection

public protocol MyProtocol: AnyObject, Sendable {
    var name: String { get }
}

extension Container {
    // The issue's `static let myThing = Factory<MyProtocol> { fatalError() }`, without the placeholder.
    public static let myThing: SyncFactory<any MyProtocol> = LinkedFactory()
    public static let myThrowingThing: SyncThrowingFactory<any MyProtocol> = LinkedFactory(scope: .cached)
    public static let myAsyncThing: AsyncFactory<any MyProtocol> = LinkedFactory()
    public static let myAsyncThrowingThing: AsyncThrowingFactory<any MyProtocol> = LinkedFactory(scope: .shared)
    /// Declared, never registered anywhere: resolving its production resolver stops.
    public static let unregisteredThing: SyncFactory<any MyProtocol> = LinkedFactory()
}
