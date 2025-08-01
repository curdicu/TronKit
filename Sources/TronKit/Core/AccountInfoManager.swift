import BigInt
import Combine
import HsExtensions

// 账户信息管理器，负责管理 TRX 余额、TRC20 余额及账户激活状态
class AccountInfoManager {
    // 账户信息存储
    private let storage: AccountInfoStorage

    // 初始化，注入存储依赖
    init(storage: AccountInfoStorage) {
        self.storage = storage
    }

    // TRX 余额变更通知
    private let trxBalanceSubject = PassthroughSubject<BigUInt, Never>()
    // TRC20 余额变更通知
    private let trc20BalanceSubject = PassthroughSubject<(Address, BigUInt), Never>()

    // 当前账户 TRX 余额
    var trxBalance: BigUInt {
        storage.trxBalance ?? 0
    }

    // 账户是否激活
    var accountActive: Bool = true
}

extension AccountInfoManager {
    // TRX 余额发布者（响应式）
    var trxBalancePublisher: AnyPublisher<BigUInt, Never> {
        trxBalanceSubject.eraseToAnyPublisher()
    }

    // 查询指定 TRC20 合约余额
    func trc20Balance(contractAddress: Address) -> BigUInt {
        storage.trc20Balance(address: contractAddress.base58) ?? 0
    }

    // TRC20 余额发布者
    func trc20BalancePublisher(contractAddress: Address) -> AnyPublisher<BigUInt, Never> {
        trc20BalanceSubject.filter { $0.0 == contractAddress }.map(\(.1)).eraseToAnyPublisher()
    }

    // 处理账户信息响应，更新余额和激活状态
    func handle(accountInfoResponse: AccountInfoResponse) {
        accountActive = true
        let trxBalance = BigUInt(accountInfoResponse.balance)
        storage.save(trxBalance: trxBalance)
        trxBalanceSubject.send(trxBalance)

        storage.clearTrc20Balances()
        for (address, value) in accountInfoResponse.trc20 {
            storage.save(trc20Balance: value, address: address.base58)
            trc20BalanceSubject.send((address, value))
        }
    }

    // 处理账户未激活的情况
    func handleInactiveAccount() {
        accountActive = false
        trxBalanceSubject.send(BigUInt.zero)
    }
}
