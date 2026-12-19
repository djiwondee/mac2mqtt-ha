import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct ListMoveTests {
    @Test(arguments: [
        ([0], 2, ["B", "A", "C", "D"], [1]),        // eins nach unten
        ([2], 1, ["A", "C", "B", "D"], [1]),        // eins nach oben
        ([0], 4, ["B", "C", "D", "A"], [3]),        // ans Ende
        ([3], 0, ["D", "A", "B", "C"], [0]),        // an den Anfang
        ([0, 2], 4, ["B", "D", "A", "C"], [2, 3]),  // mehrere
        ([1], 1, ["A", "B", "C", "D"], [1]),        // unverändert
        ([7], 0, ["A", "B", "C", "D"], [])          // ungültig
    ])
    func moves(from: [Int], to: Int, expected: [String], selection: [Int]) {
        var list = ["A", "B", "C", "D"]
        #expect(list.move(IndexSet(from), before: to) == IndexSet(selection))
        #expect(list == expected)
    }
}
