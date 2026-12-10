import Foundation
import IOKit
import SDRKit

/// An SDR receiver currently attached to the USB bus.
struct AttachedSDR: Identifiable, Equatable, Sendable {
    let id = UUID()
    let vendorID: Int
    let productID: Int
    let name: String
    let vendor: SDRUSBVendor

    var idString: String {
        String(format: "%04x:%04x", vendorID, productID)
    }
}

/// Reads USB device descriptors directly from IOKit. This is deliberately
/// independent of SoapySDR: a dongle with no SoapySDR module still shows up on
/// USB, and the UI can then name the missing module instead of claiming that
/// nothing is connected.
enum USBProbe {
    static func attachedSDRs() -> [AttachedSDR] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IOUSBHostDevice"),
                                           &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var found: [AttachedSDR] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            var propertiesReference: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service,
                                                    &propertiesReference,
                                                    kCFAllocatorDefault,
                                                    0) == KERN_SUCCESS,
                  let properties = propertiesReference?.takeRetainedValue() as? [String: Any],
                  let vendorID = (properties["idVendor"] as? NSNumber)?.intValue,
                  let productID = (properties["idProduct"] as? NSNumber)?.intValue,
                  let vendor = SDRUSBCatalog.vendor(vendorID: vendorID, productID: productID) else {
                continue
            }

            let productName = (properties["USB Product Name"] as? String)
                ?? (properties["kUSBProductString"] as? String)
                ?? vendor.displayName
            let name = productName.isEmpty ? vendor.displayName : "\(vendor.displayName) · \(productName)"
            found.append(AttachedSDR(vendorID: vendorID,
                                     productID: productID,
                                     name: name,
                                     vendor: vendor))
        }
        return found
    }
}
