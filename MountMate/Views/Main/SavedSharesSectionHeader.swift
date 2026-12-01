//  Created by homielab.com

import SwiftUI

/// Header of "Saved Network Shares" with Mount All / Unmount All buttons for
/// the saved shares. A button only shows while it has something to act on.
struct SavedSharesSectionHeader: View {
  /// The saved shares shown in the section.
  let shares: [NetworkShare]
  @ObservedObject private var networkManager = NetworkMountManager.shared

  var body: some View {
    let candidates = SavedShareBulkRules.candidates(
      shares: shares, mountedIDs: networkManager.mountedShareIDs)
    HStack {
      Label("Saved Network Shares", systemImage: "server.rack")
      Spacer()
      if !candidates.mount.isEmpty || networkManager.isMountingSavedShares {
        SectionHeaderButton(
          systemImage: "play.fill", label: "Mount All Saved Shares",
          isBusy: networkManager.isMountingSavedShares, action: mountAll)
      }
      if !candidates.unmount.isEmpty || networkManager.isUnmountingSavedShares {
        SectionHeaderButton(
          systemImage: "eject.fill", label: "Unmount All Saved Shares",
          isBusy: networkManager.isUnmountingSavedShares, action: unmountAll)
      }
    }
    .padding(.trailing, 4)
  }

  private func mountAll() {
    networkManager.mountAllShares(trigger: .popover) { failures in
      NetworkMountManager.reportMountAllFailures(failures)
    }
  }

  private func unmountAll() {
    networkManager.unmountAllShares { failures in
      NetworkMountManager.reportUnmountAllFailures(failures, offerForce: true)
    }
  }
}
