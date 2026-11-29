import Declaration
import DependencyInjection

// Container.client takes a String parameter, and the macro is given an Int: must not build.
final class MistypedParameter {
    @ConstructorInjected(Container.client, 42) var client: Client
}
