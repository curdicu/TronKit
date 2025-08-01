import BigInt
import Foundation
import ObjectMapper

// HexIntTransform 用于将十六进制字符串转换为 Int 类型
struct HexIntTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> Int? {
        guard let hexString = value as? String else {
            return nil
        }

        return Int(hexString.hs.stripHexPrefix(), radix: 16)
    }

    func transformToJSON(_: Int?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// HexStringTransform 用于直接转换字符串
struct HexStringTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> String? {
        value as? String
    }

    func transformToJSON(_: String?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// HexDataArrayTransform 用于将十六进制字符串数组转换为 Data 数组
struct HexDataArrayTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> [Data]? {
        guard let hexStrings = value as? [String] else {
            return nil
        }

        return hexStrings.compactMap(\.hs.hexData)
    }

    func transformToJSON(_: [Data]?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// HexDataTransform 用于将十六进制字符串转换为 Data 类型
struct HexDataTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> Data? {
        guard let hexString = value as? String else {
            return nil
        }

        return hexString.hs.hexData
    }

    func transformToJSON(_: Data?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// HexAddressTransform 用于将十六进制字符串转换为 Address 类型
struct HexAddressTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> Address? {
        guard let hexString = value as? String, let hexData = hexString.hs.hexData else {
            return nil
        }

        return try? Address(raw: hexData)
    }

    func transformToJSON(_: Address?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// StringAddressTransform 用于将 base58 字符串转换为 Address 类型
struct StringAddressTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> Address? {
        guard let base58String = value as? String else {
            return nil
        }

        return try? Address(address: base58String)
    }

    func transformToJSON(_: Address?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// HexBigUIntTransform 用于将十六进制字符串转换为大整数 BigUInt 类型
struct HexBigUIntTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> BigUInt? {
        guard let hexString = value as? String else {
            return nil
        }

        return BigUInt(hexString.hs.stripHexPrefix(), radix: 16)
    }

    func transformToJSON(_: BigUInt?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// StringIntTransform 用于将字符串转换为 Int 类型
struct StringIntTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> Int? {
        guard let string = value as? String else {
            return nil
        }

        return Int(string)
    }

    func transformToJSON(_: Int?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}

// StringBigUIntTransform 用于将字符串转换为大整数 BigUInt 类型
struct StringBigUIntTransform: TransformType {
    func transformFromJSON(_ value: Any?) -> BigUInt? {
        guard let string = value as? String else {
            return nil
        }

        return BigUInt(string)
    }

    func transformToJSON(_: BigUInt?) -> String? {
        fatalError("transformToJSON(_:) has not been implemented")
    }
}
