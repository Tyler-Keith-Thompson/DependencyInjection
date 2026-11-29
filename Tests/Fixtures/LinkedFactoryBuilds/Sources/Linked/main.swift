import Declaration
import DependencyInjection

print(Container.greeter().greet())
print(Container.namedGreeter("world").greet())
