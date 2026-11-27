import XCTest
@testable import MacGuardCore

final class LsofParserTests: XCTestCase {
    func testEstablishedTCPConnection() {
        let sockets = LsofParser.parse("""
        p45168
        cnc
        f286
        PTCP
        n127.0.0.1:63343->127.0.0.1:56461
        TST=ESTABLISHED
        """)

        XCTAssertEqual(sockets.count, 1)
        let socket = sockets[0]
        XCTAssertEqual(socket.pid, 45168)
        XCTAssertEqual(socket.fd, "286")
        XCTAssertEqual(socket.processName, "nc")
        XCTAssertEqual(socket.transport, "TCP")
        XCTAssertEqual(socket.local, Endpoint(host: "127.0.0.1", port: 63343))
        XCTAssertEqual(socket.remote, Endpoint(host: "127.0.0.1", port: 56461))
        XCTAssertEqual(socket.state, "ESTABLISHED")
    }

    func testIPv6ListenerAndWildcardUDP() {
        let sockets = LsofParser.parse("""
        p100
        cserver
        f4
        PTCP
        n[2a02:2168:a0b5:fc00::1]:443->[2a02:6b8:a::a]:59859
        TST=ESTABLISHED
        f5
        PTCP
        n*:57575
        TST=LISTEN
        f6
        PUDP
        n*:*
        """)

        XCTAssertEqual(sockets.count, 3)
        XCTAssertEqual(sockets[0].local.host, "2a02:2168:a0b5:fc00::1")
        XCTAssertEqual(sockets[0].local.port, 443)
        XCTAssertEqual(sockets[0].remote?.host, "2a02:6b8:a::a")
        XCTAssertEqual(sockets[0].remote?.port, 59859)
        XCTAssertEqual(sockets[1].remote, nil)
        XCTAssertEqual(sockets[1].state, "LISTEN")
        XCTAssertEqual(sockets[2].transport, "UDP")
        XCTAssertEqual(sockets[2].local, Endpoint(host: "*", port: nil))
    }

    func testDuplicatePIDAndMalformedRecord() {
        let sockets = LsofParser.parse("""
        p100
        cserver
        f4
        PTCP
        n127.0.0.1:10000->127.0.0.1:20000
        f5
        PTCP
        f6
        PUDP
        n*:53
        """)

        XCTAssertEqual(sockets.count, 2)
        XCTAssertEqual(Set(sockets.map(\.fd)), ["4", "6"])
        XCTAssertEqual(Set(sockets.map(\.pid)), [100])
    }

    func testNonUTF8CommandNameDoesNotCrash() {
        var bytes = Array("p42\nc".utf8)
        bytes.append(0xff)
        bytes.append(contentsOf: Array("\nf8\nPTCP\nn127.0.0.1:1234->127.0.0.1:443\n".utf8))
        let text = String(decoding: bytes, as: UTF8.self)

        let sockets = LsofParser.parse(text)

        XCTAssertEqual(sockets.count, 1)
        XCTAssertEqual(sockets[0].processName, "\u{fffd}")
        XCTAssertEqual(sockets[0].local.port, 1234)
        XCTAssertEqual(sockets[0].remote?.port, 443)
    }

    func testProcessListPreservesPathsWithSpaces() {
        let processes = ProcessListParser.parse("""
          123 /Applications/Workspace ONE Intelligent Hub.app/Contents/MacOS/Intelligent Hub
          456 /usr/libexec/assistantd
        """)

        XCTAssertEqual(processes.count, 2)
        XCTAssertEqual(processes[123]?.executablePath, "/Applications/Workspace ONE Intelligent Hub.app/Contents/MacOS/Intelligent Hub")
        XCTAssertEqual(processes[456]?.executablePath, "/usr/libexec/assistantd")
    }
}
