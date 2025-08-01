// 链参数管理器，负责同步和获取链上参数（如手续费、能量费等）
class ChainParameterManager {
    private let tronGridProvider: TronGridProvider
    private let storage: SyncerStorage

    // 初始化，注入依赖
    init(tronGridProvider: TronGridProvider, storage: SyncerStorage) {
        self.tronGridProvider = tronGridProvider
        self.storage = storage
    }
}

extension ChainParameterManager {
    // 获取新账户激活费用（系统合约）
    var сreateNewAccountFeeInSystemContract: Int {
        storage.chainParameter(key: "getCreateNewAccountFeeInSystemContract") ?? 1_000_000
    }

    // 获取新账户激活费用
    var сreateAccountFee: Int {
        storage.chainParameter(key: "getCreateAccountFee") ?? 100_000
    }

    // 获取普通交易手续费
    var transactionFee: Int {
        storage.chainParameter(key: "getTransactionFee") ?? 1000
    }

    // 获取能量单价
    var energyFee: Int {
        storage.chainParameter(key: "getEnergyFee") ?? 420
    }

    // 同步链参数到本地存储
    func sync() async throws {
        let parameters = try await tronGridProvider.fetchChainParameters()
        for parameter in parameters {
            storage.saveChainParameter(key: parameter.key, value: parameter.value)
        }
    }
}
