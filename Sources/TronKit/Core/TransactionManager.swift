import Combine
import Foundation

// TransactionManager 类负责管理交易数据，包括保存、装饰、处理和发布交易。
class TransactionManager {
    // 用户地址
    private let userAddress: Address
    // 交易存储器
    private let storage: TransactionStorage
    // 交易装饰器管理器
    private let decorationManager: DecorationManager

    // 发布完整交易及初始标志的主题
    private let fullTransactionsSubject = PassthroughSubject<([FullTransaction], Bool), Never>()
    // 发布带标签的完整交易主题
    private let fullTransactionsWithTagsSubject = PassthroughSubject<[(transaction: FullTransaction, tags: [TransactionTag])], Never>()

    // 构造函数，初始化用户地址、存储和装饰器
    init(userAddress: Address, storage: TransactionStorage, decorationManager: DecorationManager) {
        self.userAddress = userAddress
        self.storage = storage
        self.decorationManager = decorationManager
    }
}

extension TransactionManager {
    // 完整交易发布者
    var fullTransactionsPublisher: AnyPublisher<([FullTransaction], Bool), Never> {
        fullTransactionsSubject.eraseToAnyPublisher()
    }

    // 根据标签查询发布完整交易
    func fullTransactionsPublisher(tagQueries: [TransactionTagQuery]) -> AnyPublisher<[FullTransaction], Never> {
        fullTransactionsWithTagsSubject
            .map { transactionsWithTags in
                transactionsWithTags.compactMap { (transaction: FullTransaction, tags: [TransactionTag]) -> FullTransaction? in
                    for tagQuery in tagQueries {
                        for tag in tags {
                            if tag.conforms(tagQuery: tagQuery) {
                                return transaction
                            }
                        }
                    }
                    return nil
                }
            }
            .filter { transactions in
                transactions.count > 0
            }
            .eraseToAnyPublisher()
    }

    // 查询本地存储的完整交易并装饰
    func fullTransactions(tagQueries: [TransactionTagQuery], fromHash: Data?, limit: Int?) -> [FullTransaction] {
        let transactions = storage.transactionsBefore(tagQueries: tagQueries, hash: fromHash, limit: limit)
        return decorationManager.decorate(transactions: transactions)
    }

    // 对合约进行装饰，返回装饰结果
    func decorate(contract: Contract) -> TransactionDecoration? {
        decorationManager.decorateTransaction(contract: contract)
    }

    // 保存普通交易响应到本地，并处理内部交易
    func save(transactionResponses: [ITransactionResponse]) {
        let internalTransactionRecords = transactionResponses.compactMap { response -> InternalTransaction? in
            guard let response = response as? InternalTransactionResponse else {
                return nil
            }
            return InternalTransaction(
                transactionHash: response.txId,
                timestamp: response.blockTimestamp,
                from: response.fromAddress,
                to: response.toAddress,
                value: response.data.value,
                internalTxId: response.internalTxId
            )
        }
        var transactionRecords = internalTransactionRecords.map { internalTx in
            Transaction(hash: internalTx.transactionHash, timestamp: internalTx.timestamp, isFailed: false, confirmed: true)
        }
        storage.save(transactions: transactionRecords, replaceOnConflict: false)
        storage.save(internalTransactions: internalTransactionRecords)

        transactionRecords = transactionResponses.compactMap { response in
            guard let response = response as? TransactionResponse else {
                return nil
            }
            return Transaction(
                hash: response.txId,
                timestamp: response.blockTimestamp,
                isFailed: response.ret.contains(where: { $0.contractRet != "SUCCESS" }),
                blockNumber: response.blockNumber,
                confirmed: true,
                fee: response.ret.first?.fee,
                netUsage: response.netUsage,
                netFee: response.netFee,
                energyUsage: response.energyUsage,
                energyFee: response.energyFee,
                energyUsageTotal: response.energyUsageTotal,
                contractsMap: response.rawData.contract
            )
        }
        storage.save(transactions: transactionRecords, replaceOnConflict: true)
    }

    // 保存 TRC20 交易响应到本地
    func save(trc20TransferResponses: [Trc20TransactionResponse]) {
        let trc20TransferRecords = trc20TransferResponses.compactMap { response -> Trc20EventRecord? in
            Trc20EventRecord(
                transactionHash: response.transactionId,
                type: response.type,
                blockTimestamp: response.blockTimestamp,
                contractAddress: response.tokenInfo.address,
                from: response.from,
                to: response.to,
                value: response.value,
                tokenName: response.tokenInfo.name,
                tokenSymbol: response.tokenInfo.symbol,
                tokenDecimal: response.tokenInfo.decimals
            )
        }
        let transactionRecords = trc20TransferRecords.map { transfer in
            Transaction(hash: transfer.transactionHash, timestamp: transfer.blockTimestamp, isFailed: false, confirmed: true)
        }
        storage.save(transactions: transactionRecords, replaceOnConflict: false)
        storage.save(trc20Transfers: trc20TransferRecords)
    }

    // 处理未处理交易，进行装饰和标签处理，并发布到订阅者
    func process(initial: Bool) {
        let transactions = storage.unprocessedTransactions()
        guard !transactions.isEmpty else {
            return
        }
        let fullTransactions = decorationManager.decorate(transactions: transactions)
        var fullTransactionsWithTags = [(transaction: FullTransaction, tags: [TransactionTag])]()
        var tagRecords = [TransactionTagRecord]()
        for fullTransaction in fullTransactions {
            let tags = fullTransaction.decoration.tags(userAddress: userAddress)
            tagRecords.append(contentsOf: tags.map {
                TransactionTagRecord(transactionHash: fullTransaction.transaction.hash, tag: $0)
            })
            fullTransactionsWithTags.append((transaction: fullTransaction, tags: tags))
        }
        storage.save(tags: tagRecords)
        storage.markProcessed()
        fullTransactionsSubject.send((fullTransactions, initial))
        fullTransactionsWithTagsSubject.send(fullTransactionsWithTags)
    }

    // 处理新创建的交易响应，保存并发布
    func handle(newTransaction response: CreatedTransactionResponse) {
        let transaction = Transaction(
            hash: response.txID,
            timestamp: response.rawData.timestamp,
            isFailed: false,
            blockNumber: nil,
            confirmed: false,
            contractsMap: response.rawData.contract
        )
        storage.save(transactions: [transaction], replaceOnConflict: true)
        process(initial: false)
    }

    // 获取所有标签化的代币
    func tagTokens() -> [TagToken] {
        do {
            return try storage.tagTokens()
        } catch {
            print("Failed to fetch tag tokens: \(error)")
            return []
        }
    }
}

// ITransactionDecorator 协议定义了合约装饰器的接口
public protocol ITransactionDecorator {
    func decoration(contract: TriggerSmartContract, internalTransactions: [InternalTransaction], events: [Event]) -> TransactionDecoration?
}
