import Foundation

public enum BLEPDUType: UInt8, Sendable, CaseIterable {
    case advInd = 0
    case advDirectInd = 1
    case advNonconnInd = 2
    case scanReq = 3
    case scanRsp = 4
    case connectInd = 5
    case advScanInd = 6
    case advExtInd = 7
    case auxConnectRsp = 8

    public var title: String {
        switch self {
        case .advInd: return "ADV_IND"
        case .advDirectInd: return "ADV_DIRECT_IND"
        case .advNonconnInd: return "ADV_NONCONN_IND"
        case .scanReq: return "SCAN_REQ"
        case .scanRsp: return "SCAN_RSP"
        case .connectInd: return "CONNECT_IND"
        case .advScanInd: return "ADV_SCAN_IND"
        case .advExtInd: return "ADV_EXT_IND"
        case .auxConnectRsp: return "AUX_CONNECT_RSP"
        }
    }

    public var carriesAdvertisingData: Bool {
        switch self {
        case .advInd, .advDirectInd, .advNonconnInd, .scanRsp, .advScanInd, .advExtInd:
            return true
        case .scanReq, .connectInd, .auxConnectRsp:
            return false
        }
    }
}

/// A de-whitened Bluetooth LE link-layer advertising PDU. The access address
/// (0x8E89BED6) and CRC may be present in the input; both are handled.
public struct BLEAdvertisingPDU: Sendable, Equatable {
    public var type: BLEPDUType?
    public var rawType: UInt8
    public var channelSelection: Bool
    public var txAddressRandom: Bool
    public var rxAddressRandom: Bool
    public var payloadLength: Int
    public var advertiserAddress: String?
    public var advertiserAddressKind: BLEAddressKind?
    public var targetAddress: String?
    public var advertisingData: Data
    public var controlData: Data?
    public var crc: Data?
    public var raw: Data

    public var typeName: String {
        type?.title ?? String(format: "PDU type 0x%02X", rawType)
    }

    /// Parses a complete on-air PDU, with or without the access address and CRC.
    public static func parse(_ data: Data) -> BLEAdvertisingPDU? {
        var bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }

        if bytes.count >= 4, bytes[0] == 0xD6, bytes[1] == 0xBE,
           bytes[2] == 0x89, bytes[3] == 0x8E {
            bytes.removeFirst(4)
        }
        guard bytes.count >= 2 else { return nil }

        let header = bytes[0]
        let rawType = header & 0x0F
        let length = Int(bytes[1] & 0x3F)
        guard bytes.count >= 2 + length else { return nil }

        let body = Array(bytes[2..<(2 + length)])
        let trailing = bytes.count > 2 + length ? Array(bytes[(2 + length)...]) : []
        let type = BLEPDUType(rawValue: rawType)
        var pdu = BLEAdvertisingPDU(type: type,
                                    rawType: rawType,
                                    channelSelection: header & 0x20 != 0,
                                    txAddressRandom: header & 0x40 != 0,
                                    rxAddressRandom: header & 0x80 != 0,
                                    payloadLength: length,
                                    advertisingData: Data(),
                                    crc: trailing.count >= 3 ? Data(trailing.prefix(3)) : nil,
                                    raw: Data(bytes))

        func address(from slice: ArraySlice<UInt8>, declaredPublic: Bool) -> (String, BLEAddressKind)? {
            guard let parsed = BLEAddress(littleEndianAdvertisingBytes: Array(slice)) else { return nil }
            return (parsed.string, parsed.kind(declaredPublic: declaredPublic))
        }

        switch type {
        case .advInd, .advNonconnInd, .advScanInd, .scanRsp:
            guard body.count >= 6 else { return pdu }
            if let value = address(from: body[0..<6], declaredPublic: !pdu.txAddressRandom) {
                pdu.advertiserAddress = value.0
                pdu.advertiserAddressKind = value.1
            }
            pdu.advertisingData = Data(body.dropFirst(6))
        case .advDirectInd:
            guard body.count >= 12 else { return pdu }
            if let value = address(from: body[0..<6], declaredPublic: !pdu.txAddressRandom) {
                pdu.advertiserAddress = value.0
                pdu.advertiserAddressKind = value.1
            }
            if let target = BLEAddress(littleEndianAdvertisingBytes: Array(body[6..<12])) {
                pdu.targetAddress = target.string
            }
        case .scanReq:
            guard body.count >= 12 else { return pdu }
            if let scanner = BLEAddress(littleEndianAdvertisingBytes: Array(body[0..<6])) {
                pdu.targetAddress = scanner.string
            }
            if let value = address(from: body[6..<12], declaredPublic: !pdu.txAddressRandom) {
                pdu.advertiserAddress = value.0
                pdu.advertiserAddressKind = value.1
            }
        case .connectInd, .auxConnectRsp:
            guard body.count >= 12 else { return pdu }
            if let initiator = BLEAddress(littleEndianAdvertisingBytes: Array(body[0..<6])) {
                pdu.targetAddress = initiator.string
            }
            if let value = address(from: body[6..<12], declaredPublic: !pdu.txAddressRandom) {
                pdu.advertiserAddress = value.0
                pdu.advertiserAddressKind = value.1
            }
            pdu.controlData = Data(body.dropFirst(12))
        case .advExtInd:
            pdu.advertisingData = Data(body)
        case .none:
            pdu.advertisingData = Data(body)
        }
        return pdu
    }

}
