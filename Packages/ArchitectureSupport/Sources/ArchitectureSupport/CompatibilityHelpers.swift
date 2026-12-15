import Foundation

/// Version detection enum for macOS and iOS
public enum OSVersion {
    case catalina
    case bigSur
    case monterey
    case ventura
    case sonoma
    case sequoia
    case futureVersion
    
    /// Returns the current OS version
    public static var current: OSVersion {
        #if os(macOS)
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion >= 26 {
            return .futureVersion
        } else if version.majorVersion >= 15 {
            return .sequoia
        } else if version.majorVersion >= 14 {
            return .sonoma
        } else if version.majorVersion >= 13 {
            return .ventura
        } else if version.majorVersion >= 12 {
            return .monterey
        } else if version.majorVersion >= 11 {
            return .bigSur
        } else {
            return .catalina
        }
        #else
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion >= 26 {
            return .futureVersion
        } else if version.majorVersion >= 18 {
            return .sequoia
        } else if version.majorVersion >= 17 {
            return .sonoma
        } else if version.majorVersion >= 16 {
            return .ventura
        } else if version.majorVersion >= 15 {
            return .monterey
        } else {
            return .bigSur
        }
        #endif
    }
    
    /// Returns true if current version is at least the specified version
    public func isAtLeast(_ version: OSVersion) -> Bool {
        switch (self, version) {
        case (.futureVersion, _): return true
        case (_, .futureVersion): return false
        case (.sequoia, .sequoia), (.sequoia, .sonoma), (.sequoia, .ventura),
             (.sequoia, .monterey), (.sequoia, .bigSur), (.sequoia, .catalina):
            return true
        case (.sonoma, .sequoia): return false
        case (.sonoma, .sonoma), (.sonoma, .ventura), (.sonoma, .monterey),
             (.sonoma, .bigSur), (.sonoma, .catalina):
            return true
        case (.ventura, .sequoia), (.ventura, .sonoma): return false
        case (.ventura, .ventura), (.ventura, .monterey), (.ventura, .bigSur),
             (.ventura, .catalina):
            return true
        case (.monterey, .sequoia), (.monterey, .sonoma), (.monterey, .ventura): return false
        case (.monterey, .monterey), (.monterey, .bigSur), (.monterey, .catalina):
            return true
        case (.bigSur, .sequoia), (.bigSur, .sonoma), (.bigSur, .ventura),
             (.bigSur, .monterey): return false
        case (.bigSur, .bigSur), (.bigSur, .catalina):
            return true
        case (.catalina, .catalina):
            return true
        default:
            return false
        }
    }
}

/// Version-gated function for SwiftUI Scene support (macOS 11+, iOS 14+)
@available(macOS 11.0, iOS 14.0, *)
public func useNativeSwiftUIScene() -> String {
    return "Using native SwiftUI Scene API for modern OS versions"
}

/// Version-gated function for async/await support (macOS 12+, iOS 15+)
@available(macOS 12.0, iOS 15.0, *)
public func useModernAsyncAwait() -> String {
    return "Using async/await patterns for concurrent operations"
}

/// Version-gated function for Structured Concurrency (macOS 13+, iOS 16+)
@available(macOS 13.0, iOS 16.0, *)
public func useStructuredConcurrency() -> String {
    return "Using Swift Concurrency's structured concurrency with Task groups and actors"
}

/// Deprecated function for backward compatibility (available until macOS 13)
@available(macOS, deprecated: 13.0, message: "Use useStructuredConcurrency() instead")
@available(iOS, deprecated: 16.0, message: "Use useStructuredConcurrency() instead")
public func legacyDispatchQueueFunction() -> String {
    return "Legacy function using GCD - use useStructuredConcurrency() instead"
}

/// Feature detection helper for Catalina (10.15) compatibility
public func isCatalinaCompatible() -> Bool {
    return OSVersion.current.isAtLeast(.catalina)
}

/// Feature detection helper for Big Sur (11.0) features
public func isBigSurAvailable() -> Bool {
    #if os(macOS)
    if #available(macOS 11.0, *) {
        return true
    }
    return false
    #else
    if #available(iOS 14.0, *) {
        return true
    }
    return false
    #endif
}

/// Feature detection helper for Monterey (12.0) features
public func isMontereyAvailable() -> Bool {
    #if os(macOS)
    if #available(macOS 12.0, *) {
        return true
    }
    return false
    #else
    if #available(iOS 15.0, *) {
        return true
    }
    return false
    #endif
}

/// Feature detection helper for Ventura (13.0) features
public func isVenturaAvailable() -> Bool {
    #if os(macOS)
    if #available(macOS 13.0, *) {
        return true
    }
    return false
    #else
    if #available(iOS 16.0, *) {
        return true
    }
    return false
    #endif
}

/// Feature detection helper for Sonoma (14.0) features
public func isSonomaAvailable() -> Bool {
    #if os(macOS)
    if #available(macOS 14.0, *) {
        return true
    }
    return false
    #else
    if #available(iOS 17.0, *) {
        return true
    }
    return false
    #endif
}

/// Feature detection helper for Sequoia (15.0) features
public func isSequoiaAvailable() -> Bool {
    #if os(macOS)
    if #available(macOS 15.0, *) {
        return true
    }
    return false
    #else
    if #available(iOS 18.0, *) {
        return true
    }
    return false
    #endif
}

/// Returns a capability string based on the current OS version
public func getCapabilityString() -> String {
    switch OSVersion.current {
    case .catalina:
        return "Catalina (10.15): Core text editing, basic UI"
    case .bigSur:
        return "Big Sur (11): SwiftUI foundations, improved frameworks"
    case .monterey:
        return "Monterey (12): Async/await, focus engine"
    case .ventura:
        return "Ventura (13): Structured concurrency, Swift regex"
    case .sonoma:
        return "Sonoma (14): SwiftUI enhancements, document picker improvements"
    case .sequoia:
        return "Sequoia (15): Advanced SwiftUI features, performance improvements"
    case .futureVersion:
        return "Future OS (26+): Next-generation APIs and capabilities"
    }
}
