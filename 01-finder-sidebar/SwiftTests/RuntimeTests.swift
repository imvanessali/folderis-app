import XCTest
@testable import FinderSidebarPanel

final class RuntimeTests: XCTestCase {
    func testPackagedRuntimeNeverMixesWithLegacySupport() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let resources = base.appendingPathComponent("中文 Folderis.app/Contents/Resources")
        let support = base.appendingPathComponent("Application Support/FinderSidebar")
        let bundled = resources.appendingPathComponent("runtime", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        XCTAssertEqual(ChatViewModel.resolveRuntime(resources: resources, support: support, required: false), support)
        XCTAssertEqual(ChatViewModel.resolveRuntime(resources: resources, support: support, required: true), bundled)
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        XCTAssertEqual(ChatViewModel.resolveRuntime(resources: resources, support: support, required: false), bundled)
    }

    func testInvalidDispatchDoesNotFallThroughToAI() {
        for output in ["", "Bad CPU type", "__FOLDERIS_LOCAL_RESULT__{", "__FOLDERIS_LOCAL_RESULT__{}"] {
            let result = ChatViewModel.decodeDispatch(output)
            XCTAssertTrue(result.matched)
            XCTAssertEqual(result.success, false)
        }
        let declined = ChatViewModel.decodeDispatch("__FOLDERIS_LOCAL_RESULT__{\"matched\":false}\nwarning")
        XCTAssertFalse(declined.matched)
    }

    func testDispatchPreservesLongUnicodeOutputWithMarkerInFilename() {
        let name = String(repeating: "长目录/", count: 5000) + "__FOLDERIS_LOCAL_RESULT__.png"
        let output = "__FOLDERIS_LOCAL_STAGE__rotate\n__FOLDERIS_LOCAL_RESULT__" +
            "{\"matched\":true,\"success\":true,\"outputs\":[\"\(name)\"]}\n"
        XCTAssertEqual(ChatViewModel.decodeDispatch(output).outputs, [name])
    }
}
