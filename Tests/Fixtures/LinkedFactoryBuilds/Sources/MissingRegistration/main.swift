import Declaration
import DependencyInjection

// Links Declaration without any @AutoRegister for Container.greeter: must fail to link.
print(Container.greeter().greet())
print(Container.namedGreeter("world").greet())
