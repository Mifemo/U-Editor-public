import XCTest
import LanguageKit

final class HTTPFileTests: XCTestCase {
    private let sample = """
    @host = https://api.test
    @token = abc

    ### List users
    GET {{host}}/users?x=1
    &y=2
    Authorization: Bearer {{token}}
    Accept: application/json

    ### Create
    POST {{host}}/users HTTP/1.1
    Content-Type: application/json

    {"a": 1}
    """

    func testParsesVariablesAndRequests() {
        let document = HTTPFile.parse(sample)
        XCTAssertEqual(document.variables, ["host": "https://api.test", "token": "abc"])
        XCTAssertEqual(document.requests.count, 2)
        let list = document.requests[0]
        XCTAssertEqual(list.name, "List users")
        XCTAssertEqual(list.method, "GET")
        XCTAssertEqual(list.url, "{{host}}/users?x=1&y=2")
        XCTAssertEqual(list.headers, [HTTPHeader(name: "Authorization", value: "Bearer {{token}}"),
                                      HTTPHeader(name: "Accept", value: "application/json")])
        XCTAssertEqual(list.body, "")
        XCTAssertEqual(list.line, 4)
        XCTAssertEqual(list.lastLine, 8)
    }

    func testParsesBodyAndDropsHTTPVersion() {
        let create = HTTPFile.parse(sample).requests[1]
        XCTAssertEqual(create.name, "Create")
        XCTAssertEqual(create.method, "POST")
        XCTAssertEqual(create.url, "{{host}}/users")
        XCTAssertEqual(create.body, "{\"a\": 1}")
        XCTAssertEqual(create.line, 10)
        XCTAssertEqual(create.lastLine, 13)
    }

    func testMethodDefaultsToGetAndNameComment() {
        let document = HTTPFile.parse("# @name login\nhttps://x.test/a\n")
        XCTAssertEqual(document.requests.count, 1)
        XCTAssertEqual(document.requests[0].method, "GET")
        XCTAssertEqual(document.requests[0].name, "login")
        XCTAssertEqual(document.requests[0].title, "login")
    }

    func testVariableValueMayContainEquals() {
        XCTAssertEqual(HTTPFile.parse("@q = a=b\nGET https://x.test/").variables["q"], "a=b")
    }

    func testRequestAtLine() {
        let document = HTTPFile.parse(sample)
        XCTAssertEqual(document.request(atLine: 4)?.name, "List users")
        XCTAssertEqual(document.request(atLine: 9)?.name, "List users")
        XCTAssertEqual(document.request(atLine: 12)?.name, "Create")
        XCTAssertNil(document.request(atLine: 0))
    }

    func testTextWithoutRequestParsesToNothing() {
        XCTAssertTrue(HTTPFile.parse("# only a comment\n\n").requests.isEmpty)
        XCTAssertTrue(HTTPFile.parse("").requests.isEmpty)
    }

    func testCRLFLineEndings() {
        let document = HTTPFile.parse("GET https://x.test/a\r\nAccept: text/plain\r\n")
        XCTAssertEqual(document.requests.first?.headers, [HTTPHeader(name: "Accept", value: "text/plain")])
    }

    func testFileNames() {
        XCTAssertTrue(HTTPFile.isHTTPFile("/a/b/api.http"))
        XCTAssertTrue(HTTPFile.isHTTPFile("api.REST"))
        XCTAssertFalse(HTTPFile.isHTTPFile("api.json"))
    }

    func testEnvironmentsMergeShared() {
        let json = #"{"$shared": {"v": "1", "k": "shared"}, "dev": {"host": "d", "k": "dev", "port": 8080}, "prod": {"host": "p"}}"#
        let environments = HTTPFile.parseEnvironments(json: json)
        XCTAssertEqual(Set(environments.keys), ["dev", "prod"])
        XCTAssertEqual(environments["dev"], ["v": "1", "k": "dev", "host": "d", "port": "8080"])
        XCTAssertEqual(environments["prod"]?["k"], "shared")
        XCTAssertTrue(HTTPFile.parseEnvironments(json: "not json").isEmpty)
    }

    func testResolveFillsVariablesAndReportsMissing() {
        let request = HTTPRequestSpec(name: "", method: "GET", url: "{{host}}/{{path}}",
                                      headers: [HTTPHeader(name: "X-Id", value: "{{id}}")], body: "{{host}}")
        let resolved = HTTPFile.resolve(request, variables: ["host": "https://h.test", "path": "p"])
        XCTAssertEqual(resolved.request.url, "https://h.test/p")
        XCTAssertEqual(resolved.request.body, "https://h.test")
        XCTAssertEqual(resolved.request.headers.first?.value, "{{id}}")
        XCTAssertEqual(resolved.missing, ["id"])
    }

    func testVariablesMayReferToEachOther() {
        let request = HTTPRequestSpec(name: "", method: "GET", url: "{{a}}")
        let resolved = HTTPFile.resolve(request, variables: ["a": "{{b}}/x", "b": "hi"])
        XCTAssertEqual(resolved.request.url, "hi/x")
        XCTAssertTrue(resolved.missing.isEmpty)
    }

    func testBuiltInVariables() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(HTTPFile.substitute("{{$timestamp}}", variables: [:], now: now).text, "1000")
        let uuid = HTTPFile.substitute("{{$uuid}}", variables: [:], now: now).text
        XCTAssertEqual(uuid.count, 36)
        XCTAssertEqual(HTTPFile.substitute("{{ nope }}", variables: [:], now: now).missing, ["nope"])
        XCTAssertEqual(HTTPFile.substitute("{{open", variables: [:], now: now).text, "{{open")
    }

    func testPrettyJSON() {
        let pretty = HTTPFile.prettyJSON(#"{"b":1,"a":"x/y"}"#)
        XCTAssertNotNil(pretty)
        XCTAssertTrue(pretty?.contains("\n") ?? false)
        XCTAssertTrue(pretty?.contains("x/y") ?? false)
        XCTAssertLessThan(pretty?.range(of: "\"a\"")?.lowerBound ?? pretty!.endIndex, pretty?.range(of: "\"b\"")?.lowerBound ?? pretty!.startIndex)
        XCTAssertNil(HTTPFile.prettyJSON("plain text"))
        XCTAssertNil(HTTPFile.prettyJSON("42"))
    }
}
