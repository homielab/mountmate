//  Created by homielab.com

import Foundation

/// Replaces the Bonjour service name Finder mounts with ("NAS._smb._tcp.local")
/// in imported shares' servers by the host name the service resolves to,
/// else the host derived from the name ("nas.local"), as Browse Network does.
enum BonjourShareHosts {
  static func resolve(
    _ shares: [NetworkShare], timeout: TimeInterval = 5,
    completion: @escaping ([NetworkShare]) -> Void
  ) {
    var pending: [(index: Int, service: DiscoveredShareService, port: Int?)] = []
    for (index, share) in shares.enumerated() {
      let (host, port) = NetworkShare.hostAndPort(fromServer: share.server)
      if let service = NetworkServiceResolver.bonjourService(inHost: host) {
        pending.append((index, service, port))
      }
    }
    guard !pending.isEmpty else {
      completion(shares)
      return
    }
    let queue = DispatchQueue(label: "com.homielab.mountmate.bonjour-share-hosts")
    let group = DispatchGroup()
    var result = shares
    for item in pending {
      let share = shares[item.index]
      group.enter()
      BonjourServiceLookup(queue: queue).start(item.service, timeout: timeout) { address in
        result[item.index].server =
          NetworkServiceResolver.importedServer(
            for: item.service, resolved: address, sourcePort: item.port,
            shareProtocol: share.shareProtocol) ?? share.server
        group.leave()
      }
    }
    group.notify(queue: queue) {
      let done = result
      DispatchQueue.main.async { completion(done) }
    }
  }
}
