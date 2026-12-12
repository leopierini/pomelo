import Foundation

/// A counting semaphore for async code. Tickets keep FIFO order without shifting the queue for each file.
public actor AsyncSemaphore {
    private var value: Int
    private var next = 0
    private var head = 0
    private var waiters: [Int: CheckedContinuation<Bool, Never>] = [:]

    public init(value: Int) {
        precondition(value >= 0, "AsyncSemaphore needs a non-negative value")
        self.value = value
    }

    /// Always acquires a slot, even when cancelled. The caller must signal it back.
    public func wait() async {
        _ = await acquire(cancellable: false)
    }

    /// False means cancellation won the race with signal and the caller owns no slot.
    func acquire(cancellable: Bool = true) async -> Bool {
        if cancellable && Task.isCancelled { return false }
        if value > 0 {
            value -= 1
            return true
        }
        let ticket = next
        next += 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiters[ticket] = $0 }
        } onCancel: {
            if cancellable { Task { await self.cancel(ticket) } }
        }
    }

    private func cancel(_ ticket: Int) {
        waiters.removeValue(forKey: ticket)?.resume(returning: false)
    }

    public func signal() {
        while head < next {
            let ticket = head
            head += 1
            if let waiter = waiters.removeValue(forKey: ticket) {
                waiter.resume(returning: true)
                return
            }
        }
        value += 1
    }
}
