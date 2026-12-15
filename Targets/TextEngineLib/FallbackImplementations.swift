#if os(macOS)
import Foundation

/// Catalina (10.15) compatibility layer providing fallback implementations
/// for APIs that were introduced in later macOS versions
public struct CatalinaCompatibilityLayer {
    /// Provides a string encoding type that may not be available in Catalina
    public static func getPreferredStringEncoding() -> String.Encoding {
        // Catalina supports UTF-8 natively
        return .utf8
    }
    
    /// Graceful fallback for URL resource values (available in macOS 10.15+)
    public static func getFileSizeWithFallback(url: URL) -> Int64 {
        if #available(macOS 11.0, *) {
            // Use modern API for Big Sur and later
            do {
                let resources = try url.resourceValues(forKeys: [.fileSizeKey])
                return Int64(resources.fileSize ?? 0)
            } catch {
                return 0
            }
        } else {
            // Fallback for Catalina - use older file manager API
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                if let size = attributes[.size] as? NSNumber {
                    return Int64(size.int64Value)
                }
                return 0
            } catch {
                return 0
            }
        }
    }
    
    /// Fallback for date formatting that works on Catalina
    public static func createDateFormatter(format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = format
        return formatter
    }
    
    /// Catalina-compatible process information access
    public static func getSystemUptime() -> TimeInterval {
        if #available(macOS 11.0, *) {
            // Use modern process info property
            return ProcessInfo.processInfo.systemUptime
        } else {
            // Fallback: use kernel boot time if available
            var boottime = timeval()
            var mib = [CTL_KERN, KERN_BOOTTIME]
            var size = MemoryLayout<timeval>.size
            
            let result = sysctl(&mib, 2, &boottime, &size, nil, 0)
            if result == 0 {
                let uptime = Date().timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(boottime.tv_sec)))
                return max(0, uptime)
            }
            return 0
        }
    }
    
    /// Text encoding detection with Catalina fallback
    public static func detectTextEncoding(data: Data) -> String.Encoding {
        if #available(macOS 11.0, *) {
            // Modern detection available
            let string = String(data: data, encoding: .utf8)
            if string != nil {
                return .utf8
            }
            let latinString = String(data: data, encoding: .isoLatin1)
            if latinString != nil {
                return .isoLatin1
            }
        }
        
        // Fallback: attempt UTF-8, then Latin1
        if let _ = String(data: data, encoding: .utf8) {
            return .utf8
        } else if let _ = String(data: data, encoding: .isoLatin1) {
            return .isoLatin1
        }
        return .utf8 // Default to UTF-8
    }
    
    /// JSON encoding with Catalina compatibility
    public static func encodeJSONWithFallback<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        if #available(macOS 10.15, *) {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        } else {
            encoder.outputFormatting = .prettyPrinted
        }
        
        do {
            return try encoder.encode(value)
        } catch {
            return nil
        }
    }
}

/// Conditional API selection based on availability
public func getTextProcessingAPI() -> String {
    #if os(macOS)
    if #available(macOS 11.0, *) {
        return "Using Big Sur+ text processing APIs"
    } else if #available(macOS 10.15, *) {
        return "Using Catalina text processing APIs with fallbacks"
    } else {
        return "Unsupported: OS too old"
    }
    #else
    return "Not on macOS"
    #endif
}

/// Provides graceful degradation for unavailable string methods
public extension String {
    /// Trims whitespace and newlines, with fallback support
    var trimmedWithFallback: String {
        if #available(macOS 10.15, *) {
            return self.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            // Extremely unlikely, but provide fallback
            let trimmed = self.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count > 0 ? trimmed : self
        }
    }
    
    /// Case-insensitive comparison with fallback
    func compareCaseInsensitiveWithFallback(_ other: String) -> Bool {
        if #available(macOS 10.15, *) {
            return self.lowercased() == other.lowercased()
        } else {
            return self.lowercased() == other.lowercased()
        }
    }
}

#endif
