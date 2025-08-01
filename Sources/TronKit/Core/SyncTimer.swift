import BigInt
import Combine
import Foundation
import HsExtensions
import HsToolKit// ISyncTimerDelegate 协议定义了同步定时器的代理方法，包括状态更新和同步触发。
protocol ISyncTimerDelegate: AnyObject {
    func didUpdate(state: SyncTimer.State)
    func sync()
}

// SyncTimer 类用于管理同步定时器，根据网络连通性自动启动或停止同步，并通知代理进行同步操作。
class SyncTimer {
    // 代理对象，实现 ISyncTimerDelegate 协议
    weak var delegate: ISyncTimerDelegate?

    // 网络可达性管理器
    private let reachabilityManager: ReachabilityManager
    // 同步时间间隔
    private let syncInterval: TimeInterval
    // Combine 订阅集合
    private var cancellables = Set<AnyCancellable>()
    // 异步任务集合
    private var tasks = Set<AnyTask>()

    // 是否已启动
    private var isStarted = false
    // 定时器对象
    private var timer: Timer?

    // 当前同步状态
    private(set) var state: State = .notReady(error: Kit.SyncError.notStarted) {
        didSet {
            if state != oldValue {
                delegate?.didUpdate(state: state)
            }
        }
    }

    // 构造函数，初始化网络可达性和同步间隔
    init(reachabilityManager: ReachabilityManager, syncInterval: TimeInterval) {
        self.reachabilityManager = reachabilityManager
        self.syncInterval = syncInterval

        // 监听网络可达性变化
        reachabilityManager.$isReachable
            .sink { [weak self] reachable in
                self?.handleUpdate(reachable: reachable)
            }
            .store(in: &cancellables)
    }

    deinit {
        stop()
    }

    // 定时器触发时调用，通知代理执行同步
    @objc func onFireTimer() {
        Task { [weak self] in
            self?.delegate?.sync()
        }.store(in: &tasks)
    }

    // 启动定时器
    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: syncInterval, repeats: true) { [weak self] _ in
            self?.onFireTimer()
        }
        timer?.tolerance = 0.5
    }

    // 处理网络可达性变化，决定是否启动或停止同步
    private func handleUpdate(reachable: Bool) {
        guard isStarted else {
            return
        }

        if reachable {
            state = .ready

            DispatchQueue.main.async { [weak self] in
                self?.startTimer()
            }
        } else {
            state = .notReady(error: Kit.SyncError.noNetworkConnection)
            timer?.invalidate()
        }
    }
}

extension SyncTimer {
    // 启动同步定时器
    func start() {
        isStarted = true
        handleUpdate(reachable: reachabilityManager.isReachable)
    }

    // 停止同步定时器
    func stop() {
        isStarted = false
        cancellables = Set()
        tasks = Set()
        state = .notReady(error: Kit.SyncError.notStarted)
        timer?.invalidate()
    }
}

extension SyncTimer {
    // State 枚举定义同步定时器的状态
    enum State: Equatable {
        case ready
        case notReady(error: Error)

        public static func == (lhs: State, rhs: State) -> Bool {
            switch (lhs, rhs) {
            case (.ready, .ready): return true
            case let (.notReady(lhsError), .notReady(rhsError)): return "\(lhsError)" == "\(rhsError)"
            default: return false
            }
        }
    }
}
