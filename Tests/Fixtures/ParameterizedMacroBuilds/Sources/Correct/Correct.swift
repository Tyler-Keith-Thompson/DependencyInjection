import Declaration
import DependencyInjection

// The control: the same factory with a String parameter builds.
final class Correct {
    @Injected(Container.client, "weather") var client: Client
}

// A .unique factory takes a parameter that isn't Hashable.
extension Container {
    static let uniqueUnhashable = Factory(scope: .unique) { (parameter: Unhashable) in Client(configuration: parameter.name) }
}
