import Foundation

/// A 32-byte identifier
public struct Id: Equatable, Hashable, Comparable {
    private var bytes: [UInt8]
    
    /// Create an ID from a 32-byte array
    public init(bytes: [UInt8]) {
        precondition(bytes.count == idSize, "ID must be exactly \(idSize) bytes")
        self.bytes = bytes
    }
    
    /// Create an ID from a slice, validating the size
    public init(slice: [UInt8]) throws {
        guard slice.count == idSize else {
            throw NegentropyError.invalidIdSize
        }
        self.bytes = slice
    }
    
    /// Create an ID from Data
    public init(data: Data) throws {
        guard data.count == idSize else {
            throw NegentropyError.invalidIdSize
        }
        self.bytes = Array(data)
    }
    
    /// Create an ID filled with zeros
    public init() {
        self.bytes = Array(repeating: 0, count: idSize)
    }
    
    /// Get the bytes as an array
    public func toBytes() -> [UInt8] {
        return bytes
    }
    
    /// Get the bytes as Data
    public func toData() -> Data {
        return Data(bytes)
    }
    
    /// Access individual bytes
    public subscript(index: Int) -> UInt8 {
        get {
            return bytes[index]
        }
        set {
            bytes[index] = newValue
        }
    }
    
    /// Get a slice of the ID
    public subscript(range: Range<Int>) -> ArraySlice<UInt8> {
        return bytes[range]
    }
    
    // MARK: - Comparable
    
    public static func < (lhs: Id, rhs: Id) -> Bool {
        for i in 0..<idSize {
            if lhs.bytes[i] < rhs.bytes[i] {
                return true
            } else if lhs.bytes[i] > rhs.bytes[i] {
                return false
            }
        }
        return false
    }
}

// MARK: - Collection-like properties

extension Id {
    /// The number of bytes in the ID
    public var count: Int {
        return idSize
    }
    
    /// Iterate over bytes
    public var enumerated: EnumeratedSequence<[UInt8]> {
        return bytes.enumerated()
    }
}

// MARK: - CustomStringConvertible

extension Id: CustomStringConvertible {
    public var description: String {
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - CustomDebugStringConvertible

extension Id: CustomDebugStringConvertible {
    public var debugDescription: String {
        return "Id(\(description))"
    }
}
