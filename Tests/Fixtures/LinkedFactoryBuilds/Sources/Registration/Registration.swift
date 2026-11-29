import Declaration
import DependencyInjection

struct EnglishGreeter: Greeter {
    func greet() -> String { "hello" }
}

// A private function: the registration beside it is public, so its symbol reaches the link.
@AutoRegister(Container.greeter)
private func makeGreeter() -> any Greeter { EnglishGreeter() }
