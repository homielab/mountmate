//  Created by homielab.com

import XCTest

@testable import MountMate

final class ServerMountGateTests: XCTestCase {
  func testEndingAMountFreesTheServerOnce() {
    let gate = ServerMountGate()
    let lease = gate.acquire()
    lease.endUnlessDeferred()
    lease.release()
    XCTAssertNotNil(gate.tryAcquire())
    // Released twice would let a third mount in alongside the second.
    XCTAssertNil(gate.tryAcquire())
  }

  func testTimedOutMountKeepsTheServerUntilItFinishes() {
    let gate = ServerMountGate()
    let lease = gate.acquire()
    lease.releaseLater(maxWait: 60)
    lease.endUnlessDeferred()
    XCTAssertNil(gate.tryAcquire())

    lease.release()
    XCTAssertNotNil(gate.tryAcquire())
  }

  func testTimedOutMountFreesTheServerAfterMaxWait() {
    let gate = ServerMountGate()
    let lease = gate.acquire()
    lease.releaseLater(maxWait: 0.05)
    lease.endUnlessDeferred()
    let next = expectation(description: "next mount starts")
    DispatchQueue.global().async {
      _ = gate.acquire()
      next.fulfill()
    }
    wait(for: [next], timeout: 5)
  }
}
