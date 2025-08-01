import Foundation

// TransactionSender 类负责发送交易，包括 TRX 主币转账和 TRC20 代币转账。
class TransactionSender {
    // TronGrid 网络提供者
    private let tronGridProvider: TronGridProvider

    // 构造函数，初始化 TronGridProvider
    init(tronGridProvider: TronGridProvider) {
        self.tronGridProvider = tronGridProvider
    }
}

// 扩展 TransactionSender，提供异步发送交易的方法
extension TransactionSender {
    // 发送交易，根据合约类型（TransferContract 或 TriggerSmartContract）进行处理
    // contract: 交易合约对象
    // signer: 签名器
    // feeLimit: 智能合约调用的最大手续费（仅 TriggerSmartContract 需要）
    // 返回创建的交易响应
    func sendTransaction(contract: Contract, signer: Signer, feeLimit: Int?) async throws -> CreatedTransactionResponse {
        var createdTransaction: CreatedTransactionResponse

        // 仅支持特定合约类型
        guard let contract = contract as? SupportedContract else {
            throw Kit.SendError.notSupportedContract
        }

        switch contract {
        case let transfer as TransferContract:
            // TRX 主币转账
            createdTransaction = try await tronGridProvider.createTransaction(ownerAddress: transfer.ownerAddress.hex, toAddress: transfer.toAddress.hex, amount: transfer.amount)

        case let smartContract as TriggerSmartContract:
            // 智能合约调用（如 TRC20 转账）
            guard let functionSelector = smartContract.functionSelector,
                  let parameter = smartContract.parameter,
                  let feeLimit
            else {
                throw Kit.SendError.invalidParameter
            }
            createdTransaction = try await tronGridProvider.triggerSmartContract(
                ownerAddress: smartContract.ownerAddress.hex,
                contractAddress: smartContract.contractAddress.hex,
                functionSelector: functionSelector,
                parameter: parameter,
                feeLimit: feeLimit
            )
        default: throw Kit.SendError.notSupportedContract
        }

        // 解析原始交易数据并校验
        let rawData = try Protocol_Transaction.raw(serializedData: createdTransaction.rawDataHex)
        guard rawData.contract.count == 1,
              let contractMessage = rawData.contract.first,
              try contractMessage.parameter.value == (contract.protoMessage.serializedData())
        else {
            throw Kit.SendError.abnormalSend
        }

        // 对交易进行签名
        let signature = try signer.signature(hash: createdTransaction.txID)
        var transaction = Protocol_Transaction()
        transaction.rawData = rawData
        transaction.signature = [signature]

        // 广播交易到链上
        try await tronGridProvider.broadcastTransaction(hexData: transaction.serializedData())

        return createdTransaction
    }
}
