import BigInt
import Combine
import Foundation
import HdWalletKit
import HsCryptoKit
import HsToolKit

// TronKit 的核心类，负责管理同步、账户、交易、费用等模块
public class Kit {
    // 同步器，负责区块链数据同步
    private let syncer: Syncer
    // 账户信息管理器，管理账户余额和状态
    private let accountInfoManager: AccountInfoManager
    // 交易管理器，管理本地交易数据
    private let transactionManager: TransactionManager
    // 交易发送器，负责发送交易到链上
    private let transactionSender: TransactionSender
    // 手续费提供者，估算和获取交易费用
    private let feeProvider: FeeProvider

    // 当前钱包地址
    public let address: Address
    // 当前网络类型（主网、测试网等）
    public let network: Network
    // 唯一标识符
    public let uniqueId: String
    // 日志工具
    public let logger: Logger

    // 初始化方法，注入各个核心组件
    init(address: Address, network: Network, uniqueId: String, syncer: Syncer, accountInfoManager: AccountInfoManager, transactionManager: TransactionManager, transactionSender: TransactionSender, feeProvider: FeeProvider, logger: Logger) {
        self.address = address
        self.network = network
        self.uniqueId = uniqueId
        self.accountInfoManager = accountInfoManager
        self.transactionManager = transactionManager
        self.transactionSender = transactionSender
        self.syncer = syncer
        self.feeProvider = feeProvider
        self.logger = logger
    }
}

// Public API 扩展，提供外部调用接口
public extension Kit {
    // 最新区块高度
    var lastBlockHeight: Int? {
        syncer.lastBlockHeight
    }

    // 同步状态
    var syncState: SyncState {
        syncer.state
    }

    // 账户是否激活
    var accountActive: Bool {
        accountInfoManager.accountActive
    }

    // TRX 余额
    var trxBalance: BigUInt {
        accountInfoManager.trxBalance
    }

    // 钱包接收地址
    var receiveAddress: Address {
        address
    }

    // 区块高度发布者（响应式）
    var lastBlockHeightPublisher: AnyPublisher<Int, Never> {
        syncer.$lastBlockHeight.eraseToAnyPublisher()
    }

    // 同步状态发布者（响应式）
    var syncStatePublisher: AnyPublisher<SyncState, Never> {
        syncer.$state.eraseToAnyPublisher()
    }

    // TRX 余额发布者（响应式）
    var trxBalancePublisher: AnyPublisher<BigUInt, Never> {
        accountInfoManager.trxBalancePublisher
    }

    // 所有交易发布者（响应式）
    var allTransactionsPublisher: AnyPublisher<([FullTransaction], Bool), Never> {
        transactionManager.fullTransactionsPublisher
    }

    // 查询指定 TRC20 合约余额
    func trc20Balance(contractAddress: Address) -> BigUInt {
        accountInfoManager.trc20Balance(contractAddress: contractAddress)
    }

    // TRC20 余额发布者
    func trc20BalancePublisher(contractAddress: Address) -> AnyPublisher<BigUInt, Never> {
        accountInfoManager.trc20BalancePublisher(contractAddress: contractAddress)
    }

    // 按标签查询交易（响应式）
    func transactionsPublisher(tagQueries: [TransactionTagQuery]) -> AnyPublisher<[FullTransaction], Never> {
        transactionManager.fullTransactionsPublisher(tagQueries: tagQueries)
    }

    // 按标签查询交易（同步）
    func transactions(tagQueries: [TransactionTagQuery], fromHash: Data? = nil, limit: Int? = nil) -> [FullTransaction] {
        transactionManager.fullTransactions(tagQueries: tagQueries, fromHash: fromHash, limit: limit)
    }

    // 估算合约手续费
    func estimateFee(contract: Contract) async throws -> [Fee] {
        try await feeProvider.estimateFee(contract: contract)
    }

    // 对合约进行装饰，返回可读性更强的交易信息
    func decorate(contract: Contract) -> TransactionDecoration? {
        transactionManager.decorate(contract: contract)
    }

    // 构造 TRX 转账合约
    func transferContract(toAddress: Address, value: Int) -> TransferContract {
        TransferContract(amount: value, ownerAddress: address, toAddress: toAddress)
    }

    // 构造 TRC20 转账智能合约
    func transferTrc20TriggerSmartContract(contractAddress: Address, toAddress: Address, amount: BigUInt) -> TriggerSmartContract {
        let transferMethod = TransferMethod(to: toAddress, value: amount)
        let data = transferMethod.encodedABI().hs.hex
        let parameter = ContractMethodHelper.encodedABI(methodId: Data(), arguments: transferMethod.arguments).hs.hex

        return TriggerSmartContract(
            data: data,
            ownerAddress: address,
            contractAddress: contractAddress,
            callValue: nil,
            callTokenValue: nil,
            tokenId: nil,
            functionSelector: TransferMethod.methodSignature,
            parameter: parameter
        )
    }

    // 获取所有已标记的代币
    func tagTokens() -> [TagToken] {
        transactionManager.tagTokens()
    }

    // 发送交易（支持 TRX、TRC20 等）
    func send(contract: Contract, signer: Signer, feeLimit: Int? = 0) async throws {
        let newTransaction = try await transactionSender.sendTransaction(contract: contract, signer: signer, feeLimit: feeLimit)
        transactionManager.handle(newTransaction: newTransaction)
    }

    // 检查账户是否激活
    func accountActive(address: Address) async throws -> Bool {
        try await feeProvider.isAccountActive(address: address)
    }

    // 启动同步
    func start() {
        syncer.start()
    }

    // 停止同步
    func stop() {
        syncer.stop()
    }

    // 手动刷新同步
    func refresh() {
        syncer.refresh()
    }

    // 获取指定哈希的交易（未实现）
    func fetchTransaction(hash _: Data) async throws -> FullTransaction {
        throw SyncError.notStarted
    }
}

public extension Kit {
    // 清除本地数据，保留指定文件
    static func clear(exceptFor excludedFiles: [String]) throws {
        let fileManager = FileManager.default
        let fileUrls = try fileManager.contentsOfDirectory(at: dataDirectoryUrl(), includingPropertiesForKeys: nil)

        for filename in fileUrls {
            if !excludedFiles.contains(where: { filename.lastPathComponent.contains($0) }) {
                try fileManager.removeItem(at: filename)
            }
        }
    }

    // 创建 Kit 实例
    static func instance(address: Address, network: Network, walletId: String, apiKey: String?, minLogLevel: Logger.Level = .error) throws -> Kit {
        let logger = Logger(minLogLevel: minLogLevel)
        let uniqueId = "\(walletId)-\(network.rawValue)"

        let networkManager = NetworkManager(logger: logger)
        let reachabilityManager = ReachabilityManager()
        let databaseDirectoryUrl = try dataDirectoryUrl()
        let syncerStorage = SyncerStorage(databaseDirectoryUrl: databaseDirectoryUrl, databaseFileName: "syncer-state-storage-\(uniqueId)")
        let accountInfoStorage = AccountInfoStorage(databaseDirectoryUrl: databaseDirectoryUrl, databaseFileName: "account-info-storage-\(uniqueId)")
        let transactionStorage = TransactionStorage(databaseDirectoryUrl: databaseDirectoryUrl, databaseFileName: "transactions-storage-\(uniqueId)")

        let accountInfoManager = AccountInfoManager(storage: accountInfoStorage)
        let decorationManager = DecorationManager(userAddress: address, storage: transactionStorage)
        let transactionManager = TransactionManager(userAddress: address, storage: transactionStorage, decorationManager: decorationManager)

        let tronGridProvider = TronGridProvider(networkManager: networkManager, baseUrl: providerUrl(network: network), apiKey: apiKey)
        let chainParameterManager = ChainParameterManager(tronGridProvider: tronGridProvider, storage: syncerStorage)
        let feeProvider = FeeProvider(tronGridProvider: tronGridProvider, chainParameterManager: chainParameterManager)

        let syncTimer = SyncTimer(reachabilityManager: reachabilityManager, syncInterval: 30)
        let syncer = Syncer(accountInfoManager: accountInfoManager, transactionManager: transactionManager, chainParameterManager: chainParameterManager, syncTimer: syncTimer, tronGridProvider: tronGridProvider, storage: syncerStorage, address: address)
        let transactionSender = TransactionSender(tronGridProvider: tronGridProvider)

        let kit = Kit(
            address: address, network: network, uniqueId: uniqueId,
            syncer: syncer,
            accountInfoManager: accountInfoManager,
            transactionManager: transactionManager,
            transactionSender: transactionSender,
            feeProvider: feeProvider,
            logger: logger
        )

        decorationManager.add(transactionDecorator: Trc20TransactionDecorator(address: address))

        return kit
    }

    // 调用智能合约的静态方法
    static func call(networkManager: NetworkManager, network: Network, contractAddress: Address, data: Data, apiKey: String?) async throws -> Data {
        let tronGridProvider = TronGridProvider(networkManager: networkManager, baseUrl: providerUrl(network: network), apiKey: apiKey)
        let rpc = CallJsonRpc(contractAddress: contractAddress, data: data)

        return try await tronGridProvider.fetch(rpc: rpc)
    }

    // 获取本地数据目录
    private static func dataDirectoryUrl() throws -> URL {
        let fileManager = FileManager.default

        let url = try fileManager
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("tron-kit", isDirectory: true)

        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)

        return url
    }

    // 获取 TronGrid API 地址
    private static func providerUrl(network: Network) -> String {
        switch network {
        case .mainNet: return "https://api.trongrid.io/"
        case .nileTestnet: return "https://nile.trongrid.io/"
        case .shastaTestnet: return "https://api.shasta.trongrid.io/"
        }
    }
}

public extension Kit {
    // 同步相关错误
    enum SyncError: Error {
        case notStarted
        case noNetworkConnection
    }

    // 发送相关错误
    enum SendError: Error {
        case notSupportedContract
        case abnormalSend
        case invalidParameter
    }
}
