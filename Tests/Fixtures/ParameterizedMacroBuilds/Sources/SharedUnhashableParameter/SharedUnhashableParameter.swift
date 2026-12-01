import Declaration
import DependencyInjection

// A .shared factory keys its cache by the parameter, and Unhashable isn't Hashable: must not build.
extension Container {
    static let sharedUnhashable = Factory(scope: .shared) { (parameter: Unhashable) async throws in Client(configuration: parameter.name) }
}
