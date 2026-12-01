import Declaration
import DependencyInjection

// A .cached factory keys its cache by the parameter, and Unhashable isn't Hashable: must not build.
extension Container {
    static let cachedUnhashable = Factory(scope: .cached) { (parameter: Unhashable) in Client(configuration: parameter.name) }
}
