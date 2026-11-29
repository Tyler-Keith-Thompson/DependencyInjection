// DI-16 spike: ModuleB supplies ModuleA's dependencies. Nothing calls into this file.
import DependencyInjection
import LinkedFactoryExampleA

public final class MyThing: MyProtocol {
    public let name: String
    public init(_ name: String) { self.name = name }
}

@AutoRegister(Container.myThing)
func register() -> any MyProtocol {
    MyThing("ModuleB sync")
}

@AutoRegister(Container.myThrowingThing)
func registerThrowing() throws -> any MyProtocol {
    MyThing("ModuleB throwing")
}

@AutoRegister(Container.myAsyncThing)
func registerAsync() async -> any MyProtocol {
    await Task.yield()
    return MyThing("ModuleB async")
}

enum Registrations {
    @AutoRegister(Container.myAsyncThrowingThing)
    static func asyncThrowing() async throws -> any MyProtocol {
        MyThing("ModuleB async throwing")
    }
}
