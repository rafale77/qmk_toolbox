import Foundation

/// Maps a USB vendor/product ID pair (plus revision BCD where the
/// bootloader variant depends on it) to a bootloader type. Pure lookup,
/// kept separate from USBListener so it can be unit tested.
enum BootloaderTypeResolver {
    static func deviceType(vendorID: UInt16, productID: UInt16, revisionBCD: UInt16) -> BootloaderType {
        switch vendorID {
        case 0x03EB: // Atmel Corporation
            switch productID {
            case 0x2045:
                return .lufaMs
            case 0x2067:
                // Unicode Ψ
                return revisionBCD == 0x0936 ? .qmkHid : .lufaHid
            // ATmega16U2, ATmega32U2, ATmega16U4, ATmega32U4, AT90USB64, AT90USB162, AT90USB128
            case 0x2FEF, 0x2FF0, 0x2FF3, 0x2FF4, 0x2FF9, 0x2FFA, 0x2FFB:
                // Unicode Ψ
                return revisionBCD == 0x0936 ? .qmkDfu : .atmelDfu
            case 0x6124:
                return .atmelSamBa
            default:
                break
            }
        case 0x0483: // STMicroelectronics
            if productID == 0xDF11 {
                return .stm32Dfu
            }
        case 0x1209: // pid.codes
            if productID == 0x2302 { // Keyboardio Atreus 2 Bootloader
                return .caterina
            }
        case 0x16C0: // Van Ooijen Technische Informatica
            switch productID {
            case 0x0478:
                return .halfKay
            case 0x0483:
                return .avrIsp
            case 0x05DC:
                return .usbAsp
            case 0x05DF:
                return .bootloadHid
            default:
                break
            }
        case 0x1781: // MECANIQUE
            if productID == 0x0C9F {
                return .usbTinyIsp
            }
        case 0x1B4F: // Spark Fun Electronics
            switch productID {
            case 0x9203, 0x9205, 0x9207: // Pro Micro 3V3/8MHz, Pro Micro 5V/16MHz, LilyPad 3V3/8MHz (and some Pro Micro clones)
                return .caterina
            default:
                break
            }
        case 0x1C11: // Input Club Inc.
            if productID == 0xB007 {
                return .kiibohdDfu
            }
            break
        case 0x1EAF: // Leaflabs
            if productID == 0x0003 {
                return .stm32duino
            }
        case 0x1FFB: // Pololu Corporation
            if productID == 0x0101 { // A-Star 32U4
                return .caterina
            }
        case 0x2341: // Arduino SA
            switch productID {
            case 0x0036, 0x0037: // Leonardo, Micro
                return .caterina
            default:
                break
            }
        case 0x2A03: // dog hunter AG
            switch productID {
            case 0x0036, 0x0037, 0x0040: // Leonardo, Micro, ETH
                return .caterina
            default:
                break
            }
        case 0x239A: // Adafruit
            switch productID {
            case 0x000C, 0x000D, 0x000E: // Feather 32U4, ItsyBitsy 32U4 3V3/8MHz, ItsyBitsy 32U4 5V/16MHz
                return .caterina
            default:
                break
            }
        case 0x28E9:
            if productID == 0x0189 {
                return .gd32vDfu
            }
        case 0x2E8A: // Raspberry Pi
            switch productID {
            case 0x0003: // RP2040 BOOTSEL
                return .picotool
            case 0x000F: // RP2350 BOOTSEL
                return .picotool
            default:
                break
            }
        case 0x314B: // Geehy Semiconductor Co. Ltd.
            if productID == 0x0106 {
                return .apm32Dfu
            }
        case 0x342D: // WestBerryTech
            if productID == 0xDFA0 {
                return .wb32Dfu
            }
        default:
            break
        }

        return .none
    }
}
