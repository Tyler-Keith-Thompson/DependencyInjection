import Declaration
import DependencyInjection

struct EnglishGreeter: Greeter {
    func greet() -> String { "hello" }
}

// A private function: the registration beside it is public, so its symbol reaches the link.
@AutoRegister(Container.greeter)
private func makeGreeter() -> any Greeter { EnglishGreeter() }

struct NamedGreeter: Greeter {
    let name: String
    func greet() -> String { "hello \(name)" }
}

@AutoRegister(Container.namedGreeter)
private func makeNamedGreeter(name: String) -> any Greeter { NamedGreeter(name: name) }
