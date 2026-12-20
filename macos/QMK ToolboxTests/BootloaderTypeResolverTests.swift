import XCTest
@testable import QMK_Toolbox

final class BootloaderTypeResolverTests: XCTestCase {
    private func resolve(_ vendorID: UInt16, _ productID: UInt16, _ revisionBCD: UInt16 = 0) -> BootloaderType {
        BootloaderTypeResolver.deviceType(vendorID: vendorID, productID: productID, revisionBCD: revisionBCD)
    }

    func testAtmelFamily() {
        XCTAssertEqual(resolve(0x03EB, 0x2FF4), .atmelDfu)
        XCTAssertEqual(resolve(0x03EB, 0x2FEF), .atmelDfu)
        XCTAssertEqual(resolve(0x03EB, 0x2067), .lufaHid)
        XCTAssertEqual(resolve(0x03EB, 0x2045), .lufaMs)
        XCTAssertEqual(resolve(0x03EB, 0x6124), .atmelSamBa)
    }

    func testQMKRevisionDistinguishesVariants() {
        // Revision BCD 0x0936 (Ψ) marks QMK-built bootloaders.
        XCTAssertEqual(resolve(0x03EB, 0x2FF4, 0x0936), .qmkDfu)
        XCTAssertEqual(resolve(0x03EB, 0x2067, 0x0936), .qmkHid)
        XCTAssertEqual(resolve(0x03EB, 0x2FF4, 0x0001), .atmelDfu)
        XCTAssertEqual(resolve(0x03EB, 0x2067, 0x0001), .lufaHid)
    }

    func testCaterinaDevices() {
        XCTAssertEqual(resolve(0x2341, 0x0036), .caterina) // Arduino Leonardo
        XCTAssertEqual(resolve(0x2341, 0x0037), .caterina) // Arduino Micro
        XCTAssertEqual(resolve(0x1B4F, 0x9205), .caterina) // Pro Micro
        XCTAssertEqual(resolve(0x239A, 0x000C), .caterina) // Feather 32U4
        XCTAssertEqual(resolve(0x1209, 0x2302), .caterina) // Atreus 2
    }

    func testDFUDevices() {
        XCTAssertEqual(resolve(0x0483, 0xDF11), .stm32Dfu)
        XCTAssertEqual(resolve(0x28E9, 0x0189), .gd32vDfu)
        XCTAssertEqual(resolve(0x314B, 0x0106), .apm32Dfu)
        XCTAssertEqual(resolve(0x342D, 0xDFA0), .wb32Dfu)
        XCTAssertEqual(resolve(0x1C11, 0xB007), .kiibohdDfu)
        XCTAssertEqual(resolve(0x1EAF, 0x0003), .stm32duino)
    }

    func testAVRProgrammers() {
        XCTAssertEqual(resolve(0x16C0, 0x0483), .avrIsp)
        XCTAssertEqual(resolve(0x16C0, 0x05DC), .usbAsp)
        XCTAssertEqual(resolve(0x16C0, 0x0478), .halfKay)
        XCTAssertEqual(resolve(0x16C0, 0x05DF), .bootloadHid)
        XCTAssertEqual(resolve(0x1781, 0x0C9F), .usbTinyIsp)
    }

    func testPicotool() {
        XCTAssertEqual(resolve(0x2E8A, 0x0003), .picotool) // RP2040 BOOTSEL
        XCTAssertEqual(resolve(0x2E8A, 0x000F), .picotool) // RP2350 BOOTSEL
    }

    func testUnknownDevices() {
        XCTAssertEqual(resolve(0x0000, 0x0000), .none)
        XCTAssertEqual(resolve(0x03EB, 0xFFFF), .none) // known vendor, unknown product
        XCTAssertEqual(resolve(0x0483, 0x0000), .none)
        XCTAssertEqual(resolve(0x2E8A, 0x0001), .none)
    }
}
