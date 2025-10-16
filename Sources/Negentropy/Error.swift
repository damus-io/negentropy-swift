import Foundation

/// Negentropy errors
public enum NegentropyError: Error, Equatable {
    /// ID too big
    case idTooBig
    
    /// Invalid ID size
    case invalidIdSize
    
    /// Frame size limit too small
    case frameSizeLimitTooSmall
    
    /// Not sealed
    case notSealed
    
    /// Already sealed
    case alreadySealed
    
    /// Already built initial message
    case alreadyBuiltInitialMessage
    
    /// Initiator error
    case initiator
    
    /// Non-initiator error
    case nonInitiator
    
    /// Unexpected mode
    case unexpectedMode(UInt64)
    
    /// Parse ends prematurely
    case parseEndsPrematurely
    
    /// Protocol version not found
    case protocolVersionNotFound
    
    /// Invalid protocol version
    case invalidProtocolVersion
    
    /// Unsupported protocol version
    case unsupportedProtocolVersion
    
    /// Conversion error
    case conversionError
    
    /// Bad range
    case badRange
}

extension NegentropyError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .idTooBig:
            return "ID too big"
        case .invalidIdSize:
            return "Invalid ID size"
        case .frameSizeLimitTooSmall:
            return "Frame size limit too small"
        case .notSealed:
            return "Not sealed"
        case .alreadySealed:
            return "Already sealed"
        case .alreadyBuiltInitialMessage:
            return "Already built initial message"
        case .initiator:
            return "Initiator not asking for have/need IDs"
        case .nonInitiator:
            return "Non-initiator asking for have/need IDs"
        case .unexpectedMode(let mode):
            return "Unexpected mode: \(mode)"
        case .parseEndsPrematurely:
            return "Parse ends prematurely"
        case .protocolVersionNotFound:
            return "Protocol version not found"
        case .invalidProtocolVersion:
            return "Invalid negentropy protocol version byte"
        case .unsupportedProtocolVersion:
            return "Server does not support our negentropy protocol version"
        case .conversionError:
            return "Could not convert data"
        case .badRange:
            return "Bad range"
        }
    }
}
