import Declaration
import DependencyInjection

// Container.client takes a String parameter, and the macro isn't given one: must not build.
final class MissingParameter {
    @Injected(Container.client) var client: Client
}
