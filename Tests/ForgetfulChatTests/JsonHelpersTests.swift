import Foundation
import Testing
@testable import ForgetfulChat

struct JsonHelpersTests {
    @Test func testNumbersAndBooleansAreDistinctAndRoundTrip() throws {
        let root = try #require(try JsonHelpers.decodeObject(data: Data(#"{"zero":0,"one":1,"yes":true,"no":false,"fraction":0.25,"negative":-1,"large":18446744073709551615}"#.utf8)))
        #expect((root["zero"]) == (.number(0))); #expect((root["one"]) == (.number(1)))
        #expect((root["yes"]) == (.bool(true))); #expect((root["no"]) == (.bool(false)))
        #expect((root["fraction"]) == (.number(0.25))); #expect((root["negative"]) == (.number(-1)))
        guard case .number(let large)? = root["large"] else { Issue.record("large integer lost"); return }
        #expect((large) > (0)) // JSONValue intentionally uses Double, not Int64 wrapping.
        let decoded = try JsonHelpers.decodeObject(data: JsonHelpers.data(from: .object(root)))
        #expect((decoded) == (root))
    }
    @Test func testScalarSerializationAndNonFiniteRejection() throws {
        #expect((try JsonHelpers.decodeValue(from: JsonHelpers.data(from:.number(1)), depth:0, maxDepth:1)) == (.number(1)))
        #expect(throws: (any Error).self) { try JsonHelpers.data(from: .number(.infinity)) }
        #expect(throws: (any Error).self) { try JsonHelpers.data(from: .number(.nan)) }
    }
    @Test func testSizeDepthAndObjectGuards() throws {
        #expect(throws: (any Error).self) { try JsonHelpers.decodeObjectLimiting("{\"a\":1}",maxBytes:2,maxDepth:8) }
        #expect(throws: (any Error).self) { try JsonHelpers.decodeObjectLimiting("{\"a\":{\"b\":1}}",maxBytes:100,maxDepth:1) }
        #expect((try JsonHelpers.decodeObjectLimiting("[]",maxBytes:100,maxDepth:8)) == nil)
        #expect(throws: (any Error).self) { try JsonHelpers.decodeObject(data: Data("{broken".utf8)) }
    }
    @Test func testDottedPathsRejectEmptyComponents() {
        let root:[String:JSONValue] = ["a":.object(["b":.string("value")])]
        #expect((JsonHelpers.string(at:"a.b",in:root)) == ("value"))
        #expect((JsonHelpers.value(at:"a..b",in:root)) == nil)
        #expect((JsonHelpers.value(at:".a.b",in:root)) == nil)
        #expect((JsonHelpers.value(at:"a.b.",in:root)) == nil)
    }
    @Test func testErrorMessagePriority() {
        #expect((JsonHelpers.extractErrorMessage(from:Data(#"{"error":{"message":"first"},"message":"second"}"#.utf8))) == ("first"))
        #expect((JsonHelpers.extractErrorMessage(from:Data(#"{"error":"plain"}"#.utf8))) == ("plain"))
        #expect((JsonHelpers.extractErrorMessage(from:Data("<html>failure</html>".utf8))) == nil)
    }
    @Test func testBase64WhitespaceStrictValidationAndLimit() throws {
        #expect((try JsonHelpers.base64Decode("Y\tW Jj\r\n",maxBytes:3)) == (Data("abc".utf8)))
        #expect(throws: (any Error).self) { try JsonHelpers.base64Decode("YWJj",maxBytes:2) }
        #expect(throws: (any Error).self) { try JsonHelpers.base64Decode("YW!Jj",maxBytes:100) }
        #expect(throws: (any Error).self) { try JsonHelpers.base64Decode("===",maxBytes:100) }
        #expect((try JsonHelpers.base64Decode("YQ==",maxBytes:1)) == (Data("a".utf8)))
    }
    @Test func testTextDataURIAndExactBase64Parameter() throws {
        let uri = try JsonHelpers.parseDataURI("data:text/plain;charset=utf-8;base64,YWJj",maxBytes:3)
        #expect((uri.mime) == ("text/plain")); #expect((uri.data) == (Data("abc".utf8)))
        #expect(throws: (any Error).self) { try JsonHelpers.parseDataURI("data:text/plain;base64fake,YWJj",maxBytes:3) }
        #expect(throws: (any Error).self) { try JsonHelpers.parseDataURI("data:invalid;base64,YWJj",maxBytes:3) }
    }
}
