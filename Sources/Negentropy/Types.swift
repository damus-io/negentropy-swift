import Foundation
import CryptoKit

// MARK: - Mode

/// Reconciliation mode
enum Mode: UInt8 {
    case skip = 0
    case fingerprint = 1
    case idList = 2
    
    func toUInt64() -> UInt64 {
        return UInt64(self.rawValue)
    }
    
    static func from(_ value: UInt64) throws -> Mode {
        guard let mode = Mode(rawValue: UInt8(value)) else {
            throw NegentropyError.unexpectedMode(value)
        }
        return mode
    }
}

// MARK: - Item

/// An item with a timestamp and ID
public struct Item: Equatable, Hashable {
    /// Timestamp
    public var timestamp: UInt64
    
    /// ID
    public var id: Id
    
    /// Create a new item
    public init() {
        self.timestamp = 0
        self.id = Id()
    }
    
    /// Create an item with just a timestamp
    public init(timestamp: UInt64) {
        self.timestamp = timestamp
        self.id = Id()
    }
    
    /// Create an item with timestamp and ID
    public init(timestamp: UInt64, id: Id) {
        self.timestamp = timestamp
        self.id = id
    }
}

// MARK: - Item Comparable

extension Item: Comparable {
    public static func < (lhs: Item, rhs: Item) -> Bool {
        if lhs.timestamp != rhs.timestamp {
            return lhs.timestamp < rhs.timestamp
        }
        return lhs.id < rhs.id
    }
}

// MARK: - Bound

/// A bound representing a range boundary
public struct Bound: Equatable {
    /// The item at this bound
    public var item: Item
    
    /// The length of the ID to consider
    public var idLength: Int
    
    /// Create a new bound
    public init() {
        self.item = Item()
        self.idLength = 0
    }
    
    /// Create a bound from an item
    public init(item: Item) {
        self.item = item
        self.idLength = idSize
    }
    
    /// Create a bound with just a timestamp
    public init(timestamp: UInt64) {
        self.item = Item(timestamp: timestamp)
        self.idLength = 0
    }
    
    /// Create a bound with timestamp and partial ID
    public init(timestamp: UInt64, id: [UInt8]) throws {
        guard id.count <= idSize else {
            throw NegentropyError.idTooBig
        }
        
        var fullId = Id()
        for (index, byte) in id.enumerated() {
            fullId[index] = byte
        }
        
        self.item = Item(timestamp: timestamp, id: fullId)
        self.idLength = id.count
    }
}

// MARK: - Bound Comparable

extension Bound: Comparable {
    public static func < (lhs: Bound, rhs: Bound) -> Bool {
        return lhs.item < rhs.item
    }
}

// MARK: - Fingerprint

/// A fingerprint representing a set of items
public struct Fingerprint {
    private var bytes: [UInt8]
    
    init(bytes: [UInt8]) {
        precondition(bytes.count == fingerprintSize, "Fingerprint must be \(fingerprintSize) bytes")
        self.bytes = bytes
    }
    
    func toBytes() -> [UInt8] {
        return bytes
    }
}

// MARK: - Accumulator

/// Accumulator for computing fingerprints
public struct Accumulator {
    private var buffer: [UInt8]
    
    init() {
        self.buffer = Array(repeating: 0, count: idSize)
    }
    
    /// Add a 32-byte ID to the accumulator
    mutating func add(_ id: [UInt8]) throws {
        guard id.count == idSize else {
            throw NegentropyError.conversionError
        }
        
        // Multi-precision addition with carry
        var carry: UInt64 = 0
        
        // Process in 8-byte chunks (4 chunks for 32 bytes)
        for i in 0..<4 {
            let offset = i * 8
            
            // Extract 8-byte values as little-endian UInt64
            let original = buffer[offset..<(offset + 8)].withUnsafeBytes { ptr in
                ptr.loadUnaligned(as: UInt64.self)
            }
            
            let other = id[offset..<(offset + 8)].withUnsafeBytes { ptr in
                ptr.loadUnaligned(as: UInt64.self)
            }
            
            // Add with carry
            var (result, overflow1) = original.addingReportingOverflow(carry)
            let (result2, overflow2) = result.addingReportingOverflow(other)
            result = result2
            
            // Update carry for next iteration
            carry = (overflow1 || overflow2) ? 1 : 0
            
            // Write back as little-endian
            withUnsafeBytes(of: result.littleEndian) { ptr in
                for j in 0..<8 {
                    buffer[offset + j] = ptr[j]
                }
            }
        }
    }
    
    /// Compute the fingerprint for a set of size n
    func getFingerprint(count: UInt64) -> Fingerprint {
        // Encode count as varint
        let varInt = encodeVarInt(count)
        
        // Concatenate buffer and varInt
        var input = buffer
        input.append(contentsOf: varInt)
        
        // Hash using SHA-256
        let hash = SHA256.hash(data: input)
        
        // Take first 16 bytes
        let fingerprintBytes = Array(hash.prefix(fingerprintSize))
        
        return Fingerprint(bytes: fingerprintBytes)
    }
}
