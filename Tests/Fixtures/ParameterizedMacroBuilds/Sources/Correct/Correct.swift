import Declaration
import DependencyInjection

// The control: the same factory with a String parameter builds.
final class Correct {
    @Injected(Container.client, "weather") var client: Client
}
