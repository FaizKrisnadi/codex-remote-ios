import XCTest
@testable import CodexRemote

final class RPCValueTests: XCTestCase {
    func testJSONRoundTripPreservesTypes() throws {
        let original: RPCValue = .object([
            "string": .string("hello"),
            "number": .number(42),
            "flagTrue": .bool(true),
            "flagFalse": .bool(false),
            "empty": .null,
            "list": .array([.string("a"), .number(2), .bool(false)])
        ])

        let jsonObject = original.toJSONObject()
        let data = try JSONSerialization.data(withJSONObject: jsonObject, options: [])
        let decodedObject = try JSONSerialization.jsonObject(with: data)
        let roundTripped = try XCTUnwrap(RPCValue.fromJSONObject(decodedObject))

        XCTAssertEqual(roundTripped, original)
        XCTAssertEqual(roundTripped["string"]?.stringValue, "hello")
        XCTAssertEqual(roundTripped["number"]?.intValue, 42)
        XCTAssertEqual(roundTripped["flagTrue"]?.boolValue, true)
        XCTAssertEqual(roundTripped["flagFalse"]?.boolValue, false)
        XCTAssertEqual(roundTripped["list"]?.arrayValue?.count, 3)
    }

    func testIntValueRejectsNonFiniteNumbers() {
        XCTAssertNil(RPCValue.number(.infinity).intValue)
        XCTAssertNil(RPCValue.number(-.infinity).intValue)
        XCTAssertNil(RPCValue.number(.nan).intValue)
        XCTAssertEqual(RPCValue.number(7.0).intValue, 7)
    }
}
