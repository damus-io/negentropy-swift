import Foundation

// MARK: - Constants

private let maxU64: UInt64 = .max
private let buckets: Int = 16
private let doubleBuckets: Int = buckets * 2

// MARK: - Negentropy

/// Negentropy set reconciliation protocol implementation
public final class Negentropy<Storage: NegentropyStorageBase> {
    private let storage: Storage
    private let frameSizeLimit: Int
    private var isInitiator: Bool
    private var lastTimestampIn: UInt64
    private var lastTimestampOut: UInt64
    
    /// Create a new Negentropy instance
    /// - Parameters:
    ///   - storage: The storage implementation to use
    ///   - frameSizeLimit: Maximum frame size (must be 0 or >= 4096)
    /// - Throws: NegentropyError.frameSizeLimitTooSmall if limit is invalid
    public init(storage: Storage, frameSizeLimit: Int = 0) throws {
        guard frameSizeLimit == 0 || frameSizeLimit >= 4096 else {
            throw NegentropyError.frameSizeLimitTooSmall
        }
        
        self.storage = storage
        self.frameSizeLimit = frameSizeLimit
        self.isInitiator = false
        self.lastTimestampIn = 0
        self.lastTimestampOut = 0
    }
    
    /// Check if this instance is the initiator
    public var initiator: Bool {
        return isInitiator
    }
    
    /// Set initiator status (for resuming initiation flow)
    public func setInitiator(_ value: Bool) {
        isInitiator = value
    }
    
    /// Initiate reconciliation and create the initial message
    /// - Returns: The initial message bytes
    /// - Throws: NegentropyError.alreadyBuiltInitialMessage if already initiated
    public func initiate() throws -> [UInt8] {
        guard !isInitiator else {
            throw NegentropyError.alreadyBuiltInitialMessage
        }
        
        isInitiator = true
        
        let storageSize = try storage.size()
        let bytes = try splitRange(lower: 0, upper: storageSize, upperBound: Bound(timestamp: maxU64))
        
        var output = [UInt8(protocolVersion)]
        output.append(contentsOf: bytes)
        
        return output
    }
    
    /// Reconcile (server method)
    /// - Parameter query: The query bytes from the client
    /// - Returns: The response bytes
    /// - Throws: NegentropyError.initiator if this instance is the initiator
    public func reconcile(_ query: [UInt8]) throws -> [UInt8] {
        guard !isInitiator else {
            throw NegentropyError.initiator
        }
        
        var haveIds: [Id] = []
        var needIds: [Id] = []
        return try reconcileAux(query, haveIds: &haveIds, needIds: &needIds)
    }
    
    /// Reconcile with IDs (client method)
    /// - Parameters:
    ///   - query: The query bytes from the server
    ///   - haveIds: Array to fill with IDs we have that the server needs
    ///   - needIds: Array to fill with IDs we need from the server
    /// - Returns: The next message bytes, or nil if reconciliation is complete
    /// - Throws: NegentropyError.nonInitiator if this instance is not the initiator
    public func reconcile(_ query: [UInt8], haveIds: inout [Id], needIds: inout [Id]) throws -> [UInt8]? {
        guard isInitiator else {
            throw NegentropyError.nonInitiator
        }
        
        let output = try reconcileAux(query, haveIds: &haveIds, needIds: &needIds)
        
        // If output is just the protocol version byte, reconciliation is complete
        if output.count == 1 {
            return nil
        }
        
        return output
    }
    
    // MARK: - Private Methods
    
    private func reconcileAux(_ query: [UInt8], haveIds: inout [Id], needIds: inout [Id]) throws -> [UInt8] {
        lastTimestampIn = 0
        lastTimestampOut = 0
        
        var fullOutput = [UInt8(protocolVersion)]
        var querySlice = query[...]
        
        // Read and validate protocol version
        guard let protocolVersionByte = querySlice.first else {
            throw NegentropyError.protocolVersionNotFound
        }
        querySlice.removeFirst()
        
        let receivedVersion = UInt64(protocolVersionByte)
        
        guard (0x60...0x6F).contains(receivedVersion) else {
            throw NegentropyError.invalidProtocolVersion
        }
        
        guard receivedVersion == protocolVersion else {
            if isInitiator {
                throw NegentropyError.unsupportedProtocolVersion
            } else {
                return fullOutput
            }
        }
        
        let storageSize = try storage.size()
        var prevBound = Bound()
        var prevIndex = 0
        var skip = false
        
        while !querySlice.isEmpty {
            var output: [UInt8] = []
            
            let currentBound = try decodeBound(from: &querySlice)
            let mode = try decodeMode(from: &querySlice)
            
            let lower = prevIndex
            var upper = storage.findLowerBound(first: prevIndex, last: storageSize, value: currentBound)
            
            switch mode {
            case .skip:
                skip = true
                
            case .fingerprint:
                let theirFingerprint = try getByteArray(from: &querySlice, count: fingerprintSize)
                let ourFingerprint = try storage.fingerprint(begin: lower, end: upper).toBytes()
                
                if theirFingerprint != ourFingerprint {
                    // do_skip
                    if skip {
                        skip = false
                        output.append(contentsOf: encodeBound(prevBound))
                        output.append(contentsOf: encodeMode(.skip))
                    }
                    
                    output.append(contentsOf: try splitRange(lower: lower, upper: upper, upperBound: currentBound))
                } else {
                    skip = true
                }
                
            case .idList:
                let numIds = try decodeVarInt(from: &querySlice)
                var theirElements = Set<Id>()
                
                for _ in 0..<numIds {
                    let idBytes = try getByteArray(from: &querySlice, count: idSize)
                    let id = try Id(slice: idBytes)
                    theirElements.insert(id)
                }
                
                try storage.iterate(begin: lower, end: upper) { item, _ in
                    let id = item.id
                    if !theirElements.contains(id) {
                        if self.isInitiator {
                            haveIds.append(id)
                        }
                    } else {
                        theirElements.remove(id)
                    }
                    return true
                }
                
                if isInitiator {
                    skip = true
                    needIds.append(contentsOf: theirElements)
                } else {
                    // do_skip
                    if skip {
                        skip = false
                        output.append(contentsOf: encodeBound(prevBound))
                        output.append(contentsOf: encodeMode(.skip))
                    }
                    
                    var responseIds: [UInt8] = []
                    var numResponseIds = 0
                    var endBound = currentBound
                    
                    try storage.iterate(begin: lower, end: upper) { item, index in
                        if self.exceededFrameSizeLimit(fullOutput.count + responseIds.count) {
                            endBound = Bound(item: item)
                            upper = index
                            return false
                        }
                        
                        responseIds.append(contentsOf: item.id.toBytes())
                        numResponseIds += 1
                        return true
                    }
                    
                    output.append(contentsOf: encodeBound(endBound))
                    output.append(contentsOf: encodeMode(.idList))
                    output.append(contentsOf: encodeVarInt(UInt64(numResponseIds)))
                    output.append(contentsOf: responseIds)
                    
                    fullOutput.append(contentsOf: output)
                    output.removeAll()
                }
            }
            
            if exceededFrameSizeLimit(fullOutput.count + output.count) {
                // Frame size limit exceeded: return fingerprint for remaining range
                let remainingFingerprint = try storage.fingerprint(begin: upper, end: storageSize)
                
                fullOutput.append(contentsOf: encodeBound(Bound(timestamp: maxU64)))
                fullOutput.append(contentsOf: encodeMode(.fingerprint))
                fullOutput.append(contentsOf: remainingFingerprint.toBytes())
                break
            } else {
                fullOutput.append(contentsOf: output)
            }
            
            prevIndex = upper
            prevBound = currentBound
        }
        
        return fullOutput
    }
    
    private func splitRange(lower: Int, upper: Int, upperBound: Bound) throws -> [UInt8] {
        let numElements = upper - lower
        var output: [UInt8] = []
        
        if numElements < doubleBuckets {
            // Small range: send as ID list
            output.append(contentsOf: encodeBound(upperBound))
            output.append(contentsOf: encodeMode(.idList))
            output.append(contentsOf: encodeVarInt(UInt64(numElements)))
            
            try storage.iterate(begin: lower, end: upper) { item, _ in
                output.append(contentsOf: item.id.toBytes())
                return true
            }
        } else {
            // Large range: split into buckets with fingerprints
            let itemsPerBucket = numElements / buckets
            let bucketsWithExtra = numElements % buckets
            var current = lower
            
            for i in 0..<buckets {
                let bucketSize = itemsPerBucket + (i < bucketsWithExtra ? 1 : 0)
                let fingerprint = try storage.fingerprint(begin: current, end: current + bucketSize)
                current += bucketSize
                
                let nextBound: Bound
                if current == upper {
                    nextBound = upperBound
                } else {
                    var prevItem = Item()
                    var currentItem = Item()
                    
                    try storage.iterate(begin: current - 1, end: current + 1) { item, index in
                        if index == current - 1 {
                            prevItem = item
                        } else {
                            currentItem = item
                        }
                        return true
                    }
                    
                    nextBound = try getMinimalBound(prev: prevItem, current: currentItem)
                }
                
                output.append(contentsOf: encodeBound(nextBound))
                output.append(contentsOf: encodeMode(.fingerprint))
                output.append(contentsOf: fingerprint.toBytes())
            }
        }
        
        return output
    }
    
    private func exceededFrameSizeLimit(_ size: Int) -> Bool {
        return frameSizeLimit != 0 && size > frameSizeLimit - 200
    }
    
    // MARK: - Decoding
    
    private func decodeMode(from buffer: inout ArraySlice<UInt8>) throws -> Mode {
        let modeValue = try decodeVarInt(from: &buffer)
        return try Mode.from(modeValue)
    }
    
    private func decodeTimestampIn(from buffer: inout ArraySlice<UInt8>) throws -> UInt64 {
        var timestamp = try decodeVarInt(from: &buffer)
        
        if timestamp == 0 {
            timestamp = maxU64
        } else {
            timestamp = timestamp - 1
        }
        
        let (result, overflow) = timestamp.addingReportingOverflow(lastTimestampIn)
        timestamp = overflow ? maxU64 : result
        
        lastTimestampIn = timestamp
        return timestamp
    }
    
    private func decodeBound(from buffer: inout ArraySlice<UInt8>) throws -> Bound {
        let timestamp = try decodeTimestampIn(from: &buffer)
        let length = try decodeVarInt(from: &buffer)
        let idBytes = try getBytes(from: &buffer, count: Int(length))
        
        return try Bound(timestamp: timestamp, id: idBytes)
    }
    
    // MARK: - Encoding
    
    private func encodeMode(_ mode: Mode) -> [UInt8] {
        return encodeVarInt(mode.toUInt64())
    }
    
    private func encodeTimestampOut(_ timestamp: UInt64) -> [UInt8] {
        if timestamp == maxU64 {
            lastTimestampOut = maxU64
            return encodeVarInt(0)
        }
        
        let temp = timestamp
        let delta = timestamp >= lastTimestampOut ? timestamp - lastTimestampOut : 0
        lastTimestampOut = temp
        
        return encodeVarInt(delta + 1)
    }
    
    private func encodeBound(_ bound: Bound) -> [UInt8] {
        var output: [UInt8] = []
        
        output.append(contentsOf: encodeTimestampOut(bound.item.timestamp))
        output.append(contentsOf: encodeVarInt(UInt64(bound.idLength)))
        
        let idSlice = Array(bound.item.id.toBytes().prefix(bound.idLength))
        output.append(contentsOf: idSlice)
        
        return output
    }
    
    private func getMinimalBound(prev: Item, current: Item) throws -> Bound {
        if current.timestamp != prev.timestamp {
            return Bound(timestamp: current.timestamp)
        } else {
            var sharedPrefixBytes = 0
            let currentKey = current.id.toBytes()
            let prevKey = prev.id.toBytes()
            
            for i in 0..<idSize {
                if currentKey[i] != prevKey[i] {
                    break
                }
                sharedPrefixBytes += 1
            }
            
            let prefixLength = sharedPrefixBytes + 1
            let idPrefix = Array(currentKey.prefix(prefixLength))
            
            return try Bound(timestamp: current.timestamp, id: idPrefix)
        }
    }
}
