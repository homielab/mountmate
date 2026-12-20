//  Created by homielab.com

import Foundation

/// Lets one NetFS mount at a time talk to a server: several shares of one
/// server mounting at once can deadlock macOS's NetAuthSysAgent so no NetFS
/// mount returns until it restarts (GitHub #82).
final class ServerMountGate: @unchecked Sendable {
  private let semaphore: DispatchSemaphore

  init() {
    // Created at 0 and signalled once: libdispatch aborts when a semaphore is
    // freed below the value it was created with, i.e. while a mount holds it.
    semaphore = DispatchSemaphore(value: 0)
    semaphore.signal()
  }

  /// Blocks until no other mount holds the server. Not on the main thread.
  func acquire() -> Lease {
    semaphore.wait()
    return Lease(semaphore: semaphore)
  }

  /// Takes the server only if it is free now (tests).
  func tryAcquire() -> Lease? {
    semaphore.wait(timeout: .now()) == .success ? Lease(semaphore: semaphore) : nil
  }

  /// One mount's hold on the server, released exactly once.
  final class Lease: @unchecked Sendable {
    private let semaphore: DispatchSemaphore
    private let lock = NSLock()
    private var released = false
    private var deferred = false

    fileprivate init(semaphore: DispatchSemaphore) {
      self.semaphore = semaphore
    }

    /// The mount is done: free the server, unless `releaseLater` kept it.
    func endUnlessDeferred() {
      guard lock.withLock({ !deferred }) else { return }
      release()
    }

    /// The mount call timed out but still runs: keep the server until it
    /// finishes (`release()`) or for at most `maxWait` seconds, so the next
    /// share's mount never runs alongside it.
    func releaseLater(maxWait: TimeInterval) {
      lock.withLock { deferred = true }
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + maxWait) { [self] in
        release()
      }
    }

    func release() {
      let frees = lock.withLock {
        guard !released else { return false }
        released = true
        return true
      }
      if frees { semaphore.signal() }
    }
  }
}
