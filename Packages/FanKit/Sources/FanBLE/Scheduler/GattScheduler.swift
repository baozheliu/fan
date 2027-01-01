import FanDomain
import Foundation
import OSLog

/// Strict single-flight priority GATT task scheduler (Write > Read > Poll) with generation-token isolation.
public actor GattScheduler {
    public enum Priority: Int, Sendable, Comparable {
        case write = 0
        case read = 1
        case poll = 2

        public static func < (lhs: Priority, rhs: Priority) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    private struct QueuedJob {
        let priority: Priority
        let generation: UInt64
        let run: @Sendable () async -> Void
        let cancel: @Sendable (Error) -> Void
    }

    private var generation: UInt64 = 1
    private var isExecuting = false
    private var queues: [Priority: [QueuedJob]] = [.write: [], .read: [], .poll: []]

    public init() {}

    public var currentGeneration: UInt64 {
        generation
    }

    public var pendingCount: Int {
        (queues[.write]?.count ?? 0) + (queues[.read]?.count ?? 0) + (queues[.poll]?.count ?? 0)
    }

    /// Invalidates the current session generation and immediately fails all queued jobs to prevent stale leaks or deadlocks.
    public func invalidateSession(error: Error = FanBLEError.disconnected) {
        generation &+= 1
        let drained = [
            queues[.write] ?? [],
            queues[.read] ?? [],
            queues[.poll] ?? [],
        ].flatMap { $0 }
        queues = [.write: [], .read: [], .poll: []]
        for job in drained {
            job.cancel(error)
        }
    }

    /// Enqueues an async operation under the active session generation.
    public func enqueue<T: Sendable>(
        priority: Priority,
        expectedGeneration: UInt64? = nil,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let jobGen = expectedGeneration ?? generation
        guard jobGen == generation else {
            throw FanBLEError.disconnected
        }

        return try await withCheckedThrowingContinuation { continuation in
            let job = QueuedJob(
                priority: priority,
                generation: jobGen,
                run: {
                    do {
                        let result = try await operation()
                        continuation.resume(returning: result)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                },
                cancel: { error in
                    continuation.resume(throwing: error)
                }
            )
            queues[priority, default: []].append(job)
            pumpIfNeeded()
        }
    }

    private func pumpIfNeeded() {
        guard !isExecuting else { return }
        guard let nextJob = dequeueHighestPriority() else { return }

        if nextJob.generation != generation {
            nextJob.cancel(FanBLEError.disconnected)
            pumpIfNeeded()
            return
        }

        isExecuting = true
        Task {
            await nextJob.run()
            self.finishCurrentAndContinue()
        }
    }

    private func finishCurrentAndContinue() {
        isExecuting = false
        pumpIfNeeded()
    }

    private func dequeueHighestPriority() -> QueuedJob? {
        for priority in [Priority.write, .read, .poll] {
            if var list = queues[priority], !list.isEmpty {
                let first = list.removeFirst()
                queues[priority] = list
                return first
            }
        }
        return nil
    }
}

/// Latest-value-wins write coalescer for high-frequency UI inputs such as the 0–100% speed slider.
public actor WriteCoalescer<Value: Sendable> {
    private let window: Duration
    private var latestValue: Value?
    private var scheduledTask: Task<Void, Never>?
    private var isSending = false
    private let onSend: @Sendable (Value) async throws -> Void

    public init(
        window: Duration = .milliseconds(90),
        onSend: @escaping @Sendable (Value) async throws -> Void
    ) {
        self.window = window
        self.onSend = onSend
    }

    public func submit(_ value: Value, flushImmediately: Bool = false) async throws {
        latestValue = value
        if flushImmediately {
            scheduledTask?.cancel()
            scheduledTask = nil
            try await flushLoop()
            return
        }

        guard scheduledTask == nil, !isSending else { return }
        scheduledTask = Task { [window] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            try? await self.flushFromTimer()
        }
    }

    public func cancelAll() {
        scheduledTask?.cancel()
        scheduledTask = nil
        latestValue = nil
    }

    private func flushFromTimer() async throws {
        scheduledTask = nil
        try await flushLoop()
    }

    private func flushLoop() async throws {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }

        while let value = latestValue {
            latestValue = nil
            try await onSend(value)
        }
    }
}

/// Ring buffer + OSLog + optional file observer capturing BLE GATT traces for live diagnostics.
public actor BLETraceBuffer {
    private let capacity: Int
    private let logFileURL: URL?
    private var entries: [BLETraceEntry] = []
    private var continuations: [UUID: AsyncStream<[BLETraceEntry]>.Continuation] = [:]
    private var pendingFileLines: [String] = []
    private var flushTask: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.fancontrol.app", category: "BLE")
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withTime, .withFractionalSeconds]
        return f
    }()

    public init(capacity: Int = 200, logFileURL: URL? = nil) {
        self.capacity = max(20, capacity)
        self.logFileURL = logFileURL
        if let logFileURL {
            let header = "\n=== FanControl BLE Session \(Date()) ===\n"
            if let data = header.data(using: .utf8) {
                Self.appendToFile(data, at: logFileURL)
            }
        }
    }

    public func record(
        direction: BLETraceDirection,
        characteristicUUID: String,
        summary: String,
        hexPayload: String = "",
        durationMs: Double = 0,
        errorMessage: String? = nil
    ) {
        let shortUUID = GATTUUIDs.shortLabel(for: characteristicUUID)
        let entry = BLETraceEntry(
            direction: direction,
            characteristicUUID: shortUUID,
            summary: summary,
            hexPayload: hexPayload,
            durationMs: durationMs,
            errorMessage: errorMessage
        )
        entries.append(entry)
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }

        let ts = isoFormatter.string(from: entry.timestamp)
        let line: String
        if let errorMessage {
            line = "\(ts) [\(direction.rawValue)] \(shortUUID) \(summary) ERROR=\(errorMessage)\n"
            logger.error("[\(direction.rawValue, privacy: .public)] \(shortUUID, privacy: .public) \(summary, privacy: .public) ERROR: \(errorMessage, privacy: .public)")
        } else {
            line = "\(ts) [\(direction.rawValue)] \(shortUUID) \(summary) (\(String(format: "%.1f", durationMs))ms) [\(hexPayload)]\n"
            logger.notice("[\(direction.rawValue, privacy: .public)] \(shortUUID, privacy: .public) \(summary, privacy: .public) [\(hexPayload, privacy: .public)] (\(String(format: "%.1f", durationMs), privacy: .public)ms)")
        }

        if logFileURL != nil {
            pendingFileLines.append(line)
            scheduleFileFlush()
        }

        // Only broadcast when someone (e.g. BLEDiagnosticsView) is actively subscribed
        if !continuations.isEmpty {
            let snapshot = entries
            for cont in continuations.values {
                cont.yield(snapshot)
            }
        }
    }

    private func scheduleFileFlush() {
        guard flushTask == nil, let url = logFileURL else { return }
        flushTask = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            await self?.flushPendingLines(to: url)
        }
    }

    private func flushPendingLines(to url: URL) {
        flushTask = nil
        guard !pendingFileLines.isEmpty else { return }
        let combined = pendingFileLines.joined()
        pendingFileLines.removeAll(keepingCapacity: true)
        if let data = combined.data(using: .utf8) {
            Self.appendToFile(data, at: url)
        }
    }

    private static func appendToFile(_ data: Data, at url: URL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int,
           size > 512_000
        {
            try? fm.removeItem(at: url)
        }
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: data)
            return
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }

    public func snapshot() -> [BLETraceEntry] {
        entries
    }

    public func clear() {
        entries.removeAll(keepingCapacity: true)
        for cont in continuations.values {
            cont.yield([])
        }
    }

    public func stream() -> AsyncStream<[BLETraceEntry]> {
        let id = UUID()
        let current = entries
        return AsyncStream { continuation in
            continuation.yield(current)
            self.continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id: id) }
            }
        }
    }

    private func removeContinuation(id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
