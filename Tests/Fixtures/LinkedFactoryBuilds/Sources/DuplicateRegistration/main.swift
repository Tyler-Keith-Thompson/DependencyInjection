import Declaration
import DependencyInjection

// Links two @AutoRegister for Container.greeter: must fail to link.
print(Container.greeter().greet())
print(Container.namedGreeter("world").greet())
