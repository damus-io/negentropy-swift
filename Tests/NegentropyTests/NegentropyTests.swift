import XCTest
@testable import Negentropy

final class NegentropyTests: XCTestCase {
    
    // MARK: - Encoding Tests
    
    func testEncodeVarInt() {
        XCTAssertEqual(encodeVarInt(0), [0])
        XCTAssertEqual(encodeVarInt(1), [1])
        XCTAssertEqual(encodeVarInt(127), [127])
        XCTAssertEqual(encodeVarInt(128), [0x81, 0x00])
        XCTAssertEqual(encodeVarInt(255), [0x81, 0x7F])
        XCTAssertEqual(encodeVarInt(256), [0x82, 0x00])
        XCTAssertEqual(encodeVarInt(16383), [0xFF, 0x7F])
        XCTAssertEqual(encodeVarInt(16384), [0x81, 0x80, 0x00])
    }
    
    func testDecodeVarInt() throws {
        var buffer: ArraySlice<UInt8> = [0][...]
        XCTAssertEqual(try decodeVarInt(from: &buffer), 0)
        XCTAssertTrue(buffer.isEmpty)
        
        buffer = [1][...]
        XCTAssertEqual(try decodeVarInt(from: &buffer), 1)
        
        buffer = [127][...]
        XCTAssertEqual(try decodeVarInt(from: &buffer), 127)
        
        buffer = [0x81, 0x00][...]
        XCTAssertEqual(try decodeVarInt(from: &buffer), 128)
        
        buffer = [0x81, 0x7F][...]
        XCTAssertEqual(try decodeVarInt(from: &buffer), 255)
        
        buffer = [0xFF, 0x7F][...]
        XCTAssertEqual(try decodeVarInt(from: &buffer), 16383)
    }
    
    func testEncodeDecodeVarIntRoundtrip() throws {
        let testValues: [UInt64] = [0, 1, 127, 128, 255, 256, 1000, 10000, 100000, 1000000, UInt64.max]
        
        for value in testValues {
            let encoded = encodeVarInt(value)
            var buffer = encoded[...]
            let decoded = try decodeVarInt(from: &buffer)
            XCTAssertEqual(decoded, value, "Failed roundtrip for \(value)")
            XCTAssertTrue(buffer.isEmpty, "Buffer should be empty after decoding")
        }
    }
    
    func testGetBytes() throws {
        var buffer: ArraySlice<UInt8> = [1, 2, 3, 4, 5][...]
        
        let bytes = try getBytes(from: &buffer, count: 3)
        XCTAssertEqual(bytes, [1, 2, 3])
        XCTAssertEqual(Array(buffer), [4, 5])
        
        XCTAssertThrowsError(try getBytes(from: &buffer, count: 10)) { error in
            XCTAssertEqual(error as? NegentropyError, .parseEndsPrematurely)
        }
    }
    
    // MARK: - Id Tests
    
    func testIdCreation() throws {
        let bytes = Array(repeating: UInt8(0xAA), count: 32)
        let id = Id(bytes: bytes)
        XCTAssertEqual(id.toBytes(), bytes)
    }
    
    func testIdFromSlice() throws {
        let bytes = Array(repeating: UInt8(0xBB), count: 32)
        let id = try Id(slice: bytes)
        XCTAssertEqual(id.toBytes(), bytes)
        
        // Test invalid size
        XCTAssertThrowsError(try Id(slice: [1, 2, 3])) { error in
            XCTAssertEqual(error as? NegentropyError, .invalidIdSize)
        }
    }
    
    func testIdComparison() throws {
        let id1 = try Id(slice: Array(repeating: 0x00, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id3 = try Id(slice: Array(repeating: 0x01, count: 32))
        
        XCTAssertTrue(id1 < id2)
        XCTAssertFalse(id2 < id1)
        XCTAssertEqual(id2, id3)
    }
    
    // MARK: - Item Tests
    
    func testItemComparison() throws {
        let id1 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x02, count: 32))
        
        let item1 = Item(timestamp: 100, id: id1)
        let item2 = Item(timestamp: 200, id: id1)
        let item3 = Item(timestamp: 100, id: id2)
        let item4 = Item(timestamp: 100, id: id1)
        
        // Earlier timestamp is less
        XCTAssertTrue(item1 < item2)
        
        // Same timestamp, compare by ID
        XCTAssertTrue(item1 < item3)
        
        // Equal items
        XCTAssertEqual(item1, item4)
    }
    
    // MARK: - Bound Tests
    
    func testBoundCreation() throws {
        let bound1 = Bound(timestamp: 100)
        XCTAssertEqual(bound1.item.timestamp, 100)
        XCTAssertEqual(bound1.idLength, 0)
        
        let id = try Id(slice: Array(repeating: 0xAA, count: 32))
        let item = Item(timestamp: 200, id: id)
        let bound2 = Bound(item: item)
        XCTAssertEqual(bound2.item, item)
        XCTAssertEqual(bound2.idLength, 32)
        
        let partialId: [UInt8] = [0x01, 0x02, 0x03]
        let bound3 = try Bound(timestamp: 300, id: partialId)
        XCTAssertEqual(bound3.item.timestamp, 300)
        XCTAssertEqual(bound3.idLength, 3)
    }
    
    // MARK: - Accumulator Tests
    
    func testAccumulator() throws {
        var acc = Accumulator()
        
        let id1 = Array(repeating: UInt8(0x01), count: 32)
        let id2 = Array(repeating: UInt8(0x02), count: 32)
        
        try acc.add(id1)
        try acc.add(id2)
        
        let fingerprint = acc.getFingerprint(count: 2)
        XCTAssertEqual(fingerprint.toBytes().count, 16)
    }
    
    // MARK: - Storage Tests
    
    func testStorageVectorBasic() throws {
        var storage = NegentropyStorageVector()
        
        let id1 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x02, count: 32))
        
        try storage.insert(timestamp: 100, id: id1)
        try storage.insert(timestamp: 200, id: id2)
        
        // Can't get size before sealing
        XCTAssertThrowsError(try storage.size()) { error in
            XCTAssertEqual(error as? NegentropyError, .notSealed)
        }
        
        try storage.seal()
        
        let size = try storage.size()
        XCTAssertEqual(size, 2)
        
        let item1 = try storage.getItem(at: 0)
        XCTAssertEqual(item1?.timestamp, 100)
        XCTAssertEqual(item1?.id, id1)
        
        // Can't insert after sealing
        XCTAssertThrowsError(try storage.insert(timestamp: 300, id: id1)) { error in
            XCTAssertEqual(error as? NegentropyError, .alreadySealed)
        }
    }
    
    func testStorageVectorSortingAndDedup() throws {
        var storage = NegentropyStorageVector()
        
        let id1 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x02, count: 32))
        let id3 = try Id(slice: Array(repeating: 0x03, count: 32))
        
        // Insert in non-sorted order with duplicates
        try storage.insert(timestamp: 300, id: id3)
        try storage.insert(timestamp: 100, id: id1)
        try storage.insert(timestamp: 200, id: id2)
        try storage.insert(timestamp: 100, id: id1) // duplicate
        
        try storage.seal()
        
        // Should be sorted and deduplicated
        let size = try storage.size()
        XCTAssertEqual(size, 3)
        
        let item1 = try storage.getItem(at: 0)
        XCTAssertEqual(item1?.timestamp, 100)
        
        let item2 = try storage.getItem(at: 1)
        XCTAssertEqual(item2?.timestamp, 200)
        
        let item3 = try storage.getItem(at: 2)
        XCTAssertEqual(item3?.timestamp, 300)
    }
    
    func testStorageIterate() throws {
        var storage = NegentropyStorageVector()
        
        let id1 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x02, count: 32))
        let id3 = try Id(slice: Array(repeating: 0x03, count: 32))
        
        try storage.insert(timestamp: 100, id: id1)
        try storage.insert(timestamp: 200, id: id2)
        try storage.insert(timestamp: 300, id: id3)
        try storage.seal()
        
        var items: [Item] = []
        try storage.iterate(begin: 0, end: 3) { item, _ in
            items.append(item)
            return true
        }
        
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0].timestamp, 100)
        XCTAssertEqual(items[1].timestamp, 200)
        XCTAssertEqual(items[2].timestamp, 300)
        
        // Test early termination
        items.removeAll()
        try storage.iterate(begin: 0, end: 3) { item, _ in
            items.append(item)
            return items.count < 2
        }
        XCTAssertEqual(items.count, 2)
    }
    
    func testStorageFindLowerBound() throws {
        var storage = NegentropyStorageVector()
        
        let id1 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x02, count: 32))
        let id3 = try Id(slice: Array(repeating: 0x03, count: 32))
        
        try storage.insert(timestamp: 100, id: id1)
        try storage.insert(timestamp: 200, id: id2)
        try storage.insert(timestamp: 300, id: id3)
        try storage.seal()
        
        let size = try storage.size()
        
        // Find bound at timestamp 150 (between first and second)
        let bound1 = Bound(timestamp: 150)
        let index1 = storage.findLowerBound(first: 0, last: size, value: bound1)
        XCTAssertEqual(index1, 1)
        
        // Find bound at timestamp 200 (exact match)
        let bound2 = Bound(timestamp: 200)
        let index2 = storage.findLowerBound(first: 0, last: size, value: bound2)
        XCTAssertEqual(index2, 1)
        
        // Find bound at timestamp 400 (beyond all)
        let bound3 = Bound(timestamp: 400)
        let index3 = storage.findLowerBound(first: 0, last: size, value: bound3)
        XCTAssertEqual(index3, 3)
    }
    
    // MARK: - Negentropy Reconciliation Tests
    
    func testBasicReconciliation() throws {
        // Client storage
        var clientStorage = NegentropyStorageVector()
        let id1 = try Id(slice: Array("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa".utf8))
        let id2 = try Id(slice: Array("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb".utf8))
        
        try clientStorage.insert(timestamp: 0, id: id1)
        try clientStorage.insert(timestamp: 1, id: id2)
        try clientStorage.seal()
        
        // Server storage
        var serverStorage = NegentropyStorageVector()
        let id3 = try Id(slice: Array("cccccccccccccccccccccccccccccccc".utf8))
        let id4 = try Id(slice: Array("11111111111111111111111111111111".utf8))
        
        try serverStorage.insert(timestamp: 0, id: id1) // shared
        try serverStorage.insert(timestamp: 2, id: id3)
        try serverStorage.insert(timestamp: 3, id: id4)
        try serverStorage.seal()
        
        // Client initiates
        var client = try Negentropy(storage: clientStorage, frameSizeLimit: 0)
        let initMessage = try client.initiate()
        XCTAssertFalse(initMessage.isEmpty)
        XCTAssertEqual(initMessage[0], UInt8(protocolVersion))
        
        // Server reconciles
        var server = try Negentropy(storage: serverStorage, frameSizeLimit: 0)
        let serverResponse = try server.reconcile(initMessage)
        
        // Client processes response
        var haveIds: [Id] = []
        var needIds: [Id] = []
        let clientResponse = try client.reconcile(serverResponse, haveIds: &haveIds, needIds: &needIds)
        
        // Client should have id2 that server needs
        XCTAssertTrue(haveIds.contains(id2))
        
        // Client should need id3 and id4 from server
        XCTAssertTrue(needIds.contains(id3))
        XCTAssertTrue(needIds.contains(id4))
        
        // Should be complete (no more messages)
        XCTAssertNil(clientResponse)
    }
    
    func testEmptyReconciliation() throws {
        var storage1 = NegentropyStorageVector()
        try storage1.seal()
        
        var storage2 = NegentropyStorageVector()
        try storage2.seal()
        
        var client = try Negentropy(storage: storage1, frameSizeLimit: 0)
        let initMessage = try client.initiate()
        
        var server = try Negentropy(storage: storage2, frameSizeLimit: 0)
        let serverResponse = try server.reconcile(initMessage)
        
        var haveIds: [Id] = []
        var needIds: [Id] = []
        let clientResponse = try client.reconcile(serverResponse, haveIds: &haveIds, needIds: &needIds)
        
        XCTAssertTrue(haveIds.isEmpty)
        XCTAssertTrue(needIds.isEmpty)
        XCTAssertNil(clientResponse)
    }
    
    func testIdenticalSets() throws {
        var storage1 = NegentropyStorageVector()
        let id1 = try Id(slice: Array(repeating: 0x01, count: 32))
        let id2 = try Id(slice: Array(repeating: 0x02, count: 32))
        
        try storage1.insert(timestamp: 100, id: id1)
        try storage1.insert(timestamp: 200, id: id2)
        try storage1.seal()
        
        var storage2 = NegentropyStorageVector()
        try storage2.insert(timestamp: 100, id: id1)
        try storage2.insert(timestamp: 200, id: id2)
        try storage2.seal()
        
        var client = try Negentropy(storage: storage1, frameSizeLimit: 0)
        let initMessage = try client.initiate()
        
        var server = try Negentropy(storage: storage2, frameSizeLimit: 0)
        let serverResponse = try server.reconcile(initMessage)
        
        var haveIds: [Id] = []
        var needIds: [Id] = []
        let clientResponse = try client.reconcile(serverResponse, haveIds: &haveIds, needIds: &needIds)
        
        XCTAssertTrue(haveIds.isEmpty)
        XCTAssertTrue(needIds.isEmpty)
        XCTAssertNil(clientResponse)
    }
    
    func testLargeSetReconciliation() throws {
        var clientStorage = NegentropyStorageVector(capacity: 100)
        var serverStorage = NegentropyStorageVector(capacity: 100)
        
        // Add 50 items to both (shared)
        for i in 0..<50 {
            var bytes = Array(repeating: UInt8(0), count: 32)
            bytes[0] = UInt8(i)
            let id = try Id(slice: bytes)
            try clientStorage.insert(timestamp: UInt64(i), id: id)
            try serverStorage.insert(timestamp: UInt64(i), id: id)
        }
        
        // Add 25 items only to client
        for i in 50..<75 {
            var bytes = Array(repeating: UInt8(0), count: 32)
            bytes[0] = UInt8(i)
            let id = try Id(slice: bytes)
            try clientStorage.insert(timestamp: UInt64(i), id: id)
        }
        
        // Add 25 items only to server
        for i in 75..<100 {
            var bytes = Array(repeating: UInt8(0), count: 32)
            bytes[0] = UInt8(i)
            let id = try Id(slice: bytes)
            try serverStorage.insert(timestamp: UInt64(i), id: id)
        }
        
        try clientStorage.seal()
        try serverStorage.seal()
        
        var client = try Negentropy(storage: clientStorage, frameSizeLimit: 0)
        let initMessage = try client.initiate()
        
        var server = try Negentropy(storage: serverStorage, frameSizeLimit: 0)
        let serverResponse = try server.reconcile(initMessage)
        
        var haveIds: [Id] = []
        var needIds: [Id] = []
        _ = try client.reconcile(serverResponse, haveIds: &haveIds, needIds: &needIds)
        
        // Client should have 25 items server needs
        XCTAssertEqual(haveIds.count, 25)
        
        // Client should need 25 items from server
        XCTAssertEqual(needIds.count, 25)
    }
    
    func testFrameSizeLimit() throws {
        var storage = NegentropyStorageVector()
        try storage.seal()
        
        // Test invalid frame size
        XCTAssertThrowsError(try Negentropy(storage: storage, frameSizeLimit: 100)) { error in
            XCTAssertEqual(error as? NegentropyError, .frameSizeLimitTooSmall)
        }
        
        // Test valid frame size
        XCTAssertNoThrow(try Negentropy(storage: storage, frameSizeLimit: 0))
        XCTAssertNoThrow(try Negentropy(storage: storage, frameSizeLimit: 4096))
    }
    
    func testInitiatorErrors() throws {
        var storage = NegentropyStorageVector()
        try storage.seal()
        
        var negentropy = try Negentropy(storage: storage, frameSizeLimit: 0)
        
        // First initiate should work
        _ = try negentropy.initiate()
        
        // Second initiate should fail
        XCTAssertThrowsError(try negentropy.initiate()) { error in
            XCTAssertEqual(error as? NegentropyError, .alreadyBuiltInitialMessage)
        }
        
        // Using reconcile after initiate should fail
        XCTAssertThrowsError(try negentropy.reconcile([0x61])) { error in
            XCTAssertEqual(error as? NegentropyError, .initiator)
        }
    }
    
    func testNonInitiatorErrors() throws {
        var storage = NegentropyStorageVector()
        try storage.seal()
        
        let negentropy = try Negentropy(storage: storage, frameSizeLimit: 0)
        
        // Using reconcile with IDs without being initiator should fail
        var haveIds: [Id] = []
        var needIds: [Id] = []
        XCTAssertThrowsError(try negentropy.reconcile([0x61], haveIds: &haveIds, needIds: &needIds)) { error in
            XCTAssertEqual(error as? NegentropyError, .nonInitiator)
        }
    }
}
