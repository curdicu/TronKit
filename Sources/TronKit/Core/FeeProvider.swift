import BigInt
import Foundation
import SwiftProtobuf

// 手续费提供者，负责估算不同类型交易的费用
class FeeProvider {
    private let tronGridProvider: TronGridProvider
    private let chainParameterManager: ChainParameterManager

    // 初始化，注入依赖
    init(tronGridProvider: TronGridProvider, chainParameterManager: ChainParameterManager) {
        self.tronGridProvider = tronGridProvider
        self.chainParameterManager = chainParameterManager
    }

    // 获取账户激活相关费用
    private func feesForAccountActivation() -> [Fee] {
        [
            .bandwidth(points: chainParameterManager.сreateAccountFee / chainParameterManager.transactionFee, price: chainParameterManager.transactionFee),
            .accountActivation(amount: chainParameterManager.сreateNewAccountFeeInSystemContract),
        ]
    }

    // 判断账户是否激活
    func isAccountActive(address: Address) async throws -> Bool {
        do {
            _ = try await tronGridProvider.fetchAccountInfo(address: address.base58)
            return true
        } catch let error as TronGridProvider.RequestError {
            guard case .failedToFetchAccountInfo = error else {
                throw error
            }
            return false
        }
    }
}

extension FeeProvider {
    // 估算合约手续费，支持 TRX、TRC20、资产转账等
    func estimateFee(contract: Contract) async throws -> [Fee] {
        var fees = [Fee]()
        var feeLimit: Int64 = 0

        switch contract {
        case let contract as TransferContract:
            if try await !isAccountActive(address: contract.toAddress) {
                return feesForAccountActivation()
            }
        case let contract as TransferAssetContract:
            if try await !isAccountActive(address: contract.toAddress) {
                return feesForAccountActivation()
            }
        case let contract as TriggerSmartContract:
            let energyPrice = chainParameterManager.energyFee
            let energyRequired = try await tronGridProvider.fetch(
                rpc: EstimateGasJsonRpc(
                    from: contract.ownerAddress,
                    to: contract.contractAddress,
                    amount: contract.callValue.flatMap { BigUInt($0) },
                    gasPrice: 1,
                    data: contract.data.hs.hexData!
                )
            )
            feeLimit = Int64(energyRequired * energyPrice)
            fees.append(.energy(required: energyRequired, price: energyPrice))
        default: throw FeeProvider.FeeError.notSupportedContract
        }

        guard let supportedContract = contract as? SupportedContract else {
            throw FeeProvider.FeeError.notSupportedContract
        }

        // 构造原始交易数据，估算带宽消耗
        var contractMessage = Protocol_Transaction.Contract()
        contractMessage.parameter = try Google_Protobuf_Any(message: supportedContract.protoMessage)
        contractMessage.type = supportedContract.protoContractType

        let currentTime = Int64(Date().timeIntervalSince1970 * 1000)
        var rawData = Protocol_Transaction.raw()
        rawData.contract = [contractMessage]
        rawData.refBlockBytes = Data(repeating: 0, count: 2)
        rawData.refBlockHash = Data(repeating: 0, count: 8)
        rawData.expiration = currentTime
        rawData.timestamp = currentTime
        rawData.feeLimit = feeLimit

        var transaction = Protocol_Transaction()
        transaction.rawData = rawData
        transaction.signature = [Data(repeating: 0, count: 65)]

        let bandwidthPoints = try transaction.serializedData().count + 64 // transaction + 64 (最大返回大小)
        let bandwidthPointPrice = chainParameterManager.transactionFee
        fees.append(.bandwidth(points: bandwidthPoints, price: bandwidthPointPrice))

        return fees
    }
}

extension FeeProvider {
    // 费用相关错误类型
    enum FeeError: Error {
        case notSupportedContract
    }
}

// 费用类型定义
public enum Fee {
    case bandwidth(points: Int, price: Int)
    case energy(required: Int, price: Int)
    case accountActivation(amount: Int)
}
