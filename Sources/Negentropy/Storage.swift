import Foundation

// MARK: - Storage Protocol

/// Base protocol for Negentropy storage implementations
public protocol NegentropyStorageBase {
    /// Get the number of items in storage
    func size() throws -> Int
    
    /// Get an item at a specific index
    func getItem(at index: Int) throws -> Item?
    
    /// Iterate over items in a range
    /// - Parameters:
    ///   - begin: Starting index (inclusive)
    ///   - end: Ending index (exclusive)
    ///   - callback: Callback function called for each item. Return false to stop iteration.
    func iterate(begin: Int, end: Int, callback: (Item, Int) throws -> Bool) throws
    
    /// Find the lower bound for a value in a range
    /// - Parameters:
    ///   - first: Starting index
    ///   - last: Ending index
    ///   - value: The bound to search for
    /// - Returns: The index of the lower bound
    func findLowerBound(first: Int, last: Int, value: Bound) -> Int
    
    /// Compute a fingerprint for a range of items
    /// - Parameters:
    ///   - begin: Starting index (inclusive)
    ///   - end: Ending index (exclusive)
    /// - Returns: The computed fingerprint
    func fingerprint(begin: Int, end: Int) throws -> Fingerprint
}

// MARK: - Default Fingerprint Implementation

extension NegentropyStorageBase {
    public func fingerprint(begin: Int, end: Int) throws -> Fingerprint {
        var accumulator = Accumulator()
        
        try iterate(begin: begin, end: end) { item, _ in
            try accumulator.add(item.id.toBytes())
            return true
        }
        
        let count = UInt64(end - begin)
        return accumulator.getFingerprint(count: count)
    }
}

// MARK: - Vector Storage

/// In-memory vector-based storage implementation
public final class NegentropyStorageVector: NegentropyStorageBase {
    private var items: [Item]
    private var isSealed: Bool
    
    /// Create a new empty storage
    public init() {
        self.items = []
        self.isSealed = false
    }
    
    /// Create a new storage with the specified capacity
    public init(capacity: Int) {
        self.items = []
        self.items.reserveCapacity(capacity)
        self.isSealed = false
    }
    
    /// Insert an item into storage
    /// - Parameters:
    ///   - timestamp: The timestamp for the item
    ///   - id: The ID for the item
    /// - Throws: NegentropyError.alreadySealed if storage is sealed
    public func insert(timestamp: UInt64, id: Id) throws {
        guard !isSealed else {
            throw NegentropyError.alreadySealed
        }
        
        let item = Item(timestamp: timestamp, id: id)
        items.append(item)
    }
    
    /// Seal the storage (sort and deduplicate items)
    /// After sealing, no more items can be inserted
    /// - Throws: NegentropyError.alreadySealed if already sealed
    public func seal() throws {
        guard !isSealed else {
            throw NegentropyError.alreadySealed
        }
        
        isSealed = true
        
        // Sort items
        items.sort()
        
        // Remove duplicates
        var uniqueItems: [Item] = []
        var lastItem: Item?
        
        for item in items {
            if let last = lastItem, last == item {
                continue
            }
            uniqueItems.append(item)
            lastItem = item
        }
        
        items = uniqueItems
    }
    
    /// Unseal the storage to allow modifications
    public func unseal() {
        isSealed = false
    }
    
    // MARK: - NegentropyStorageBase Implementation
    
    public func size() throws -> Int {
        try checkSealed()
        return items.count
    }
    
    public func getItem(at index: Int) throws -> Item? {
        try checkSealed()
        guard index < items.count else {
            return nil
        }
        return items[index]
    }
    
    public func iterate(begin: Int, end: Int, callback: (Item, Int) throws -> Bool) throws {
        try checkSealed()
        try checkBounds(begin: begin, end: end)
        
        for i in begin..<end {
            let shouldContinue = try callback(items[i], i)
            if !shouldContinue {
                break
            }
        }
    }
    
    public func findLowerBound(first: Int, last: Int, value: Bound) -> Int {
        var first = first
        var count = last - first
        
        while count > 0 {
            var it = first
            let step = count / 2
            it += step
            
            if items[it] < value.item {
                it += 1
                first = it
                count -= step + 1
            } else {
                count = step
            }
        }
        
        return first
    }
    
    // MARK: - Private Helpers
    
    private func checkSealed() throws {
        guard isSealed else {
            throw NegentropyError.notSealed
        }
    }
    
    private func checkBounds(begin: Int, end: Int) throws {
        guard begin <= end && end <= items.count else {
            throw NegentropyError.badRange
        }
    }
}
