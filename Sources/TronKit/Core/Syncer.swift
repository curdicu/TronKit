import HsExtensions

// Syncer 类负责同步链上数据，包括账户信息、TRC20 交易和普通交易，并管理同步状态和最新区块高度。
class Syncer {
    // 任务集合，用于管理异步任务的生命周期
    private var tasks = Set<AnyTask>()

    // 账户信息管理器
    private let accountInfoManager: AccountInfoManager
    // 交易管理器
    private let transactionManager: TransactionManager
    // 链参数管理器
    private let chainParameterManager: ChainParameterManager
    // 同步定时器
    private let syncTimer: SyncTimer
    // TronGrid 网络提供者
    private let tronGridProvider: TronGridProvider
    // 本地存储
    private let storage: SyncerStorage
    // 当前钱包地址
    private let address: Address
    // 是否正在同步
    private var syncing: Bool = false

    // 同步状态发布者
    @DistinctPublished private(set) var state: SyncState = .notSynced(error: Kit.SyncError.notStarted)
    // 最新区块高度发布者
    @DistinctPublished private(set) var lastBlockHeight: Int = 0

    // 构造函数，初始化各管理器和定时器
    init(accountInfoManager: AccountInfoManager, transactionManager: TransactionManager, chainParameterManager: ChainParameterManager,
         syncTimer: SyncTimer, tronGridProvider: TronGridProvider, storage: SyncerStorage, address: Address)
    {
        self.accountInfoManager = accountInfoManager
        self.transactionManager = transactionManager
        self.chainParameterManager = chainParameterManager
        self.syncTimer = syncTimer
        self.tronGridProvider = tronGridProvider
        self.storage = storage
        self.address = address

        syncTimer.delegate = self
        lastBlockHeight = storage.lastBlockHeight ?? 0
    }

    // 同步链参数
    private func syncChainParameters() {
        Task { [chainParameterManager] in
            try await chainParameterManager.sync()
        }
    }

    // 设置同步状态
    private func set(state: SyncState) {
        self.state = state
        if case .syncing = state {} else {
            syncing = false
        }
    }
}

extension Syncer {
    // 返回数据源信息
    var source: String {
        "RPC \(tronGridProvider.source)"
    }

    // 启动同步流程
    func start() {
        syncChainParameters()
        syncTimer.start()
    }

    // 停止同步流程
    func stop() {
        syncTimer.stop()
    }

    // 刷新同步，根据定时器状态决定是否立即同步
    func refresh() {
        switch syncTimer.state {
        case .ready:
            sync()
        case .notReady:
            syncTimer.start()
        }
    }
}

extension Syncer: ISyncTimerDelegate {
    // 定时器状态更新回调
    func didUpdate(state: SyncTimer.State) {
        switch state {
        case .ready:
            set(state: .syncing(progress: nil))
            sync()
        case let .notReady(error):
            tasks = Set()
            set(state: .notSynced(error: error))
        }
    }

    // 核心同步方法，拉取链上账户、TRC20 交易和普通交易，并保存到本地
    func sync() {
        Task { [weak self, lastBlockHeight, tronGridProvider, address, storage] in
            do {
                guard let syncer = self, !syncer.syncing else {
                    return
                }
                syncer.syncing = true

                let address = address.base58
                let newLastBlockHeight = try await tronGridProvider.fetch(rpc: BlockNumberJsonRpc())

                guard newLastBlockHeight != lastBlockHeight else {
                    self?.set(state: .synced)
                    return
                }
                storage.save(lastBlockHeight: newLastBlockHeight)
                self?.lastBlockHeight = newLastBlockHeight

                // 拉取账户信息并处理
                let response = try await tronGridProvider.fetchAccountInfo(address: address)
                self?.accountInfoManager.handle(accountInfoResponse: response)

                // 拉取 TRC20 交易
                let lastTrc20TxTimestamp = storage.lastTransactionTimestamp(apiPath: TronGridProvider.ApiPath.transactionsTrc20.rawValue) ?? 0
                var fingerprint: String?
                var completed = false
                repeat {
                    let fetchResult = try await tronGridProvider.fetchTrc20Transactions(
                        address: address,
                        minTimestamp: lastTrc20TxTimestamp + 1000,
                        fingerprint: fingerprint
                    )

                    if let lastTransaction = fetchResult.transactions.last {
                        self?.transactionManager.save(trc20TransferResponses: fetchResult.transactions)
                        storage.save(apiPath: TronGridProvider.ApiPath.transactionsTrc20.rawValue, lastTransactionTimestamp: lastTransaction.blockTimestamp)
                    }
                    fingerprint = fetchResult.fingerprint
                    completed = fetchResult.completed
                } while !completed

                // 拉取普通交易
                let lastTxTimestamp = storage.lastTransactionTimestamp(apiPath: TronGridProvider.ApiPath.transactions.rawValue) ?? 0
                fingerprint = nil
                completed = false
                repeat {
                    let fetchResult = try await tronGridProvider.fetchTransactions(
                        address: address,
                        minTimestamp: lastTxTimestamp + 1000,
                        fingerprint: fingerprint
                    )

                    if let lastTransaction = fetchResult.transactions.last {
                        self?.transactionManager.save(transactionResponses: fetchResult.transactions)
                        storage.save(apiPath: TronGridProvider.ApiPath.transactions.rawValue, lastTransactionTimestamp: lastTransaction.blockTimestamp)
                    }

                    fingerprint = fetchResult.fingerprint
                    completed = fetchResult.completed
                } while !completed

                // 处理初始同步
                self?.transactionManager.process(initial: lastTxTimestamp == 0 || lastTrc20TxTimestamp == 0)
                self?.set(state: .synced)
            } catch {
                if let requestError = error as? TronGridProvider.RequestError,
                   case .failedToFetchAccountInfo = requestError
                {
                    self?.accountInfoManager.handleInactiveAccount()
                    self?.set(state: .synced)
                } else {
                    self?.set(state: .notSynced(error: error))
                }
            }
        }.store(in: &tasks)
    }
}
