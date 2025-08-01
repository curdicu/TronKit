import BigInt
import Foundation
import HsExtensions
import HsToolKit

/// TRC20DataProvider 提供获取 TRC20 代币信息（名称、符号、小数位数）的静态方法
public enum Trc20DataProvider {
    /// 获取 TRC20 代币名称
    /// - Parameters:
    ///   - networkManager: 网络管理器
    ///   - network: 网络类型
    ///   - apiKey: 可选的 API Key
    ///   - contractAddress: 合约地址
    /// - Returns: 代币名称字符串
    public static func fetchName(networkManager: NetworkManager, network: Network, apiKey: String?, contractAddress: Address) async throws -> String {
        // 调用合约的 name() 方法获取原始数据
        let data = try await TronKit.Kit.call(networkManager: networkManager, network: network, contractAddress: contractAddress, data: NameMethod().encodedABI(), apiKey: apiKey)

        guard !data.isEmpty else {
            throw TokenError.invalidHex
        }

        // 解析 ABI 返回的参数
        let parsedArguments = try ContractMethodHelper.decodeABI(inputArguments: data, argumentTypes: [Data.self])

        guard let stringData = parsedArguments[0] as? Data else {
            throw ContractMethodFactories.DecodeError.invalidABI
        }

        guard let string = String(data: stringData, encoding: .utf8) else {
            throw TokenError.invalidHex
        }

        return string
    }

    /// 获取 TRC20 代币符号
    public static func fetchSymbol(networkManager: NetworkManager, network: Network, apiKey: String?, contractAddress: Address) async throws -> String {
        let data = try await TronKit.Kit.call(networkManager: networkManager, network: network, contractAddress: contractAddress, data: SymbolMethod().encodedABI(), apiKey: apiKey)

        guard !data.isEmpty else {
            throw TokenError.invalidHex
        }

        let parsedArguments = try ContractMethodHelper.decodeABI(inputArguments: data, argumentTypes: [Data.self])

        guard let stringData = parsedArguments[0] as? Data else {
            throw ContractMethodFactories.DecodeError.invalidABI
        }

        guard let string = String(data: stringData, encoding: .utf8) else {
            throw TokenError.invalidHex
        }

        return string
    }

    /// 获取 TRC20 代币小数位数
    public static func fetchDecimals(networkManager: NetworkManager, network: Network, apiKey: String?, contractAddress: Address) async throws -> Int {
        let data = try await TronKit.Kit.call(networkManager: networkManager, network: network, contractAddress: contractAddress, data: DecimalsMethod().encodedABI(), apiKey: apiKey)

        guard !data.isEmpty else {
            throw TokenError.invalidHex
        }

        // 取前 32 字节并转为 BigUInt
        guard let bigIntValue = BigUInt(data.prefix(32).hs.hex, radix: 16) else {
            throw TokenError.invalidHex
        }

        guard let value = Int(bigIntValue.description) else {
            throw TokenError.invalidHex
        }

        return value
    }
}

extension Trc20DataProvider {
    /// name() 合约方法定义
    class NameMethod: ContractMethod {
        override var methodSignature: String { "name()" }
        override var arguments: [Any] { [] }
    }

    /// symbol() 合约方法定义
    class SymbolMethod: ContractMethod {
        override var methodSignature: String { "symbol()" }
        override var arguments: [Any] { [] }
    }

    /// decimals() 合约方法定义
    class DecimalsMethod: ContractMethod {
        override var methodSignature: String { "decimals()" }
        override var arguments: [Any] { [] }
    }

    /// 代币相关错误类型
    public enum TokenError: Error {
        case invalidHex
        case notRegistered
        case alreadyRegistered
    }
}
