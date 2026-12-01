// ModuleB supplies ModuleA's dependencies. Nothing calls into this file.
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

// A sync function can supply an async factory.
@AutoRegister(Container.myAsyncThing)
func registerAsync() -> MyThing {
    MyThing("ModuleB async")
}

@AutoRegister(Container.myAsyncThrowingThing)
private func registerAsyncThrowing() async throws -> any MyProtocol {
    await Task.yield()
    return MyThing("ModuleB async throwing")
}

@AutoRegister(Container.myWrappedThing)
func registerWrapped(_ wrapper: Wrapper) -> any MyProtocol {
    MyThing("ModuleB wrapped \(wrapper.inner.name)")
}

@AutoRegister(Container.myNamedThing)
func registerNamed(name: String) -> any MyProtocol {
    MyThing("ModuleB sync \(name)")
}

@AutoRegister(Container.myNamedThrowingThing)
func registerNamedThrowing(_ name: String) throws -> any MyProtocol {
    MyThing("ModuleB throwing \(name)")
}

@AutoRegister(Container.myNamedAsyncThing)
func registerNamedAsync(name: String) -> MyThing {
    MyThing("ModuleB async \(name)")
}

@AutoRegister(Container.myNamedAsyncThrowingThing)
private func registerNamedAsyncThrowing(for name: String) async throws -> any MyProtocol {
    await Task.yield()
    return MyThing("ModuleB async throwing \(name)")
}
