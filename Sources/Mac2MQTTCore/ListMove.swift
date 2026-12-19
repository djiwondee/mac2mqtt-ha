import Foundation

extension Array {
    /// Verschiebt die Einträge vor die Zeile `row` (gezählt in der alten Reihenfolge, wie bei NSTableView)
    /// und liefert ihre neuen Positionen.
    public mutating func move(_ indexes: IndexSet, before row: Int) -> IndexSet {
        let valid = indexes.filteredIndexSet { indices.contains($0) }
        let moved = valid.map { self[$0] }
        for index in valid.reversed() { remove(at: index) }
        let target = Swift.min(Swift.max(row - valid.count(in: 0..<Swift.max(row, 0)), 0), count)
        insert(contentsOf: moved, at: target)
        return IndexSet(integersIn: target..<(target + moved.count))
    }
}
