import Foundation

/// Decode a variable-length integer from the buffer
/// - Parameter buffer: Mutable reference to the buffer (will be advanced)
/// - Returns: The decoded integer
/// - Throws: NegentropyError.parseEndsPrematurely if buffer ends unexpectedly
func decodeVarInt(from buffer: inout ArraySlice<UInt8>) throws -> UInt64 {
    var result: UInt64 = 0
    
    guard !buffer.isEmpty else {
        throw NegentropyError.parseEndsPrematurely
    }
    
    while !buffer.isEmpty {
        let byte = buffer.removeFirst()
        result = (result << 7) | (UInt64(byte) & 0b0111_1111)
        
        if (byte & 0b1000_0000) == 0 {
            break
        }
    }
    
    return result
}

/// Encode a UInt64 as a variable-length integer
/// - Parameter value: The value to encode
/// - Returns: The encoded bytes
func encodeVarInt(_ value: UInt64) -> [UInt8] {
    if value == 0 {
        return [0]
    }
    
    var n = value
    var output: [UInt8] = []
    
    while n > 0 {
        output.append(UInt8(n & 0x7F))
        n >>= 7
    }
    
    output.reverse()
    
    // Set the high bit on all bytes except the last
    for i in 0..<(output.count - 1) {
        output[i] |= 0x80
    }
    
    return output
}

/// Extract a specific number of bytes from the buffer
/// - Parameters:
///   - buffer: Mutable reference to the buffer (will be advanced)
///   - count: Number of bytes to extract
/// - Returns: The extracted bytes
/// - Throws: NegentropyError.parseEndsPrematurely if not enough bytes
func getBytes(from buffer: inout ArraySlice<UInt8>, count: Int) throws -> [UInt8] {
    guard buffer.count >= count else {
        throw NegentropyError.parseEndsPrematurely
    }
    
    let result = Array(buffer.prefix(count))
    buffer = buffer.dropFirst(count)
    return result
}

/// Extract a fixed-size array of bytes from the buffer
/// - Parameters:
///   - buffer: Mutable reference to the buffer (will be advanced)
///   - count: Number of bytes to extract
/// - Returns: The extracted bytes as an array
/// - Throws: NegentropyError.parseEndsPrematurely if not enough bytes
func getByteArray(from buffer: inout ArraySlice<UInt8>, count: Int) throws -> [UInt8] {
    return try getBytes(from: &buffer, count: count)
}
