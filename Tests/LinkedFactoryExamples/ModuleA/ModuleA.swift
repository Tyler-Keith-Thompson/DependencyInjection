// ModuleA declares its dependencies behind a protocol and can't build them.
import DependencyInjection

public protocol MyProtocol: AnyObject, Sendable {
    var name: String { get }
}

extension Container {
    @LazyRegister public static var myThing: SyncFactory<any MyProtocol>
    @LazyRegister(scope: .cached) public static var myThrowingThing: SyncThrowingFactory<any MyProtocol>
    @LazyRegister public static var myAsyncThing: AsyncFactory<any MyProtocol>
    @LazyRegister(scope: .shared) public static var myAsyncThrowingThing: AsyncThrowingFactory<any MyProtocol>

    // Parameterized: the registration receives the parameter.
    @LazyRegister public static var myNamedThing: ParameterizedSyncFactory<String, any MyProtocol>
    @LazyRegister(scope: .cached) public static var myNamedThrowingThing: ParameterizedSyncThrowingFactory<String, any MyProtocol>
    @LazyRegister public static var myNamedAsyncThing: ParameterizedAsyncFactory<String, any MyProtocol>
    @LazyRegister public static var myNamedAsyncThrowingThing: ParameterizedAsyncThrowingFactory<String, any MyProtocol>
}
