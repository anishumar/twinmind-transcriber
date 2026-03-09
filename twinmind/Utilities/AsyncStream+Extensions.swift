import Foundation

extension AsyncStream {
    /// Creates an AsyncStream together with its continuation for one-shot bridging.
    static func makeStream(
        of type: Element.Type = Element.self,
        bufferingPolicy limit: Continuation.BufferingPolicy = .unbounded
    ) -> (stream: AsyncStream<Element>, continuation: AsyncStream<Element>.Continuation) {
        var continuation: AsyncStream<Element>.Continuation!
        let stream = AsyncStream<Element>(bufferingPolicy: limit) { continuation = $0 }
        return (stream, continuation)
    }
}

extension AsyncThrowingStream where Failure == Error {
    static func makeStream(
        of type: Element.Type = Element.self,
        bufferingPolicy limit: Continuation.BufferingPolicy = .unbounded
    ) -> (stream: AsyncThrowingStream<Element, Error>, continuation: AsyncThrowingStream<Element, Error>.Continuation) {
        var continuation: AsyncThrowingStream<Element, Error>.Continuation!
        let stream = AsyncThrowingStream<Element, Error>(bufferingPolicy: limit) { continuation = $0 }
        return (stream, continuation)
    }
}

// MARK: - Debounced notification observation

extension NotificationCenter {
    /// Wraps a notification as an AsyncStream of Notification values.
    func stream(for name: Notification.Name, object: AnyObject? = nil) -> AsyncStream<Notification> {
        AsyncStream { continuation in
            let observer = addObserver(forName: name, object: object, queue: nil) { notification in
                continuation.yield(notification)
            }
            continuation.onTermination = { [weak self] _ in
                self?.removeObserver(observer)
            }
        }
    }
}
