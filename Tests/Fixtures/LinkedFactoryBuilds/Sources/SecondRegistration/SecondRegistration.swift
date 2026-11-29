import Declaration
import DependencyInjection

struct FrenchGreeter: Greeter {
    func greet() -> String { "bonjour" }
}

@AutoRegister(Container.greeter)
func makeFrenchGreeter() -> any Greeter { FrenchGreeter() }
