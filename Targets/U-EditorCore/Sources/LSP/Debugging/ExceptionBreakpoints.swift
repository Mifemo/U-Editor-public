import Foundation

/// Which exception filters of a debug adapter are switched on (Debug panel ▸ Exception Breakpoints). The choice is
/// remembered per adapter; before the first change the filters the adapter marks as default apply.
enum ExceptionBreakpointSettings {
    static func key(adapter: String) -> String { "debug.exceptionFilters.\(adapter)" }

    /// The remembered filter ids of `adapter`, nil when the user never changed them.
    static func chosen(adapter: String, defaults: UserDefaults = .standard) -> [String]? {
        defaults.stringArray(forKey: key(adapter: adapter))
    }

    static func save(_ ids: [String], adapter: String, defaults: UserDefaults = .standard) {
        defaults.set(ids, forKey: key(adapter: adapter))
    }

    /// The filter ids to send to the adapter: the remembered ones that the adapter still offers, or, without a
    /// remembered choice, the adapter's defaults. Always in the order the adapter lists them.
    static func effective(available: [DAPExceptionBreakpointFilter], chosen: [String]?) -> [String] {
        guard let chosen else {
            return available.filter { $0.`default` == true }.map { $0.filter }
        }
        let wanted = Set(chosen)
        return available.filter { wanted.contains($0.filter) }.map { $0.filter }
    }
}
