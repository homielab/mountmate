//  Created by homielab.com

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NetworkSharesSettingsView: View {
  @ObservedObject private var persistence = PersistenceManager.shared
  @ObservedObject private var networkManager = NetworkMountManager.shared
  @State private var showingAddSheet = false
  @State private var editingShare: NetworkShare?
  @State private var errorAlert: AppAlert?
  @State private var isImporting = false
  @State private var importMessage: String?
  @State private var isDropTargeted = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Network Shares", systemImage: "server.rack")
          .font(.headline)
        Spacer()
        Button(action: importMountedShares) {
          if isImporting {
            ProgressView().controlSize(.small)
          } else {
            Label("Import Mounted", systemImage: "square.and.arrow.down")
          }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(isImporting)
        .help("Import SMB, NFS or AFP shares that are currently mounted in Finder")

        Menu {
          Button("Export Shares…", action: exportShares)
            .disabled(persistence.networkShares.isEmpty)
          Button("Import Shares from File…", action: importSharesFromFile)
        } label: {
          Image(systemName: "arrow.up.arrow.down.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(Text("Export or Import Shares"))
        .help("Export your saved shares to a file, or import them on another Mac")

        Button(action: { showingAddSheet = true }) {
          Label("Add Share", systemImage: "plus")
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
      }

      if let importMessage {
        Text(importMessage)
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      if persistence.networkShares.isEmpty {
        emptyStateView
      } else {
        List {
          ForEach(persistence.networkShares) { share in
            NetworkShareRow(
              share: share, onEdit: { editingShare = share },
              onError: { title, message in
                // The row supplies the title matching the failed action
                // (mount or unmount).
                errorAlert = AppAlert(title: title, message: message, kind: .basic)
              })
          }
        }
        .listStyle(.inset)
        .clipShape(.rect(cornerRadius: 10))
        .overlay(
          RoundedRectangle(cornerRadius: 10)
            .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
      }

      Text("MountMate can automatically mount these SMB, NFS or AFP shares at login.")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding()
    .background {
      RoundedRectangle(cornerRadius: 12)
        .strokeBorder(
          isDropTargeted ? Color.accentColor : Color.clear,
          style: StrokeStyle(lineWidth: 2, dash: [6])
        )
        .background(isDropTargeted ? Color.accentColor.opacity(0.06) : Color.clear)
    }
    .dropDestination(for: URL.self) { urls, _ in
      importDroppedURLs(urls)
    } isTargeted: { targeted in
      isDropTargeted = targeted
    }
    .onAppear {
      networkManager.refreshMountStatus()
    }
    .sheet(isPresented: $showingAddSheet) {
      EditNetworkShareSheet(isPresented: $showingAddSheet, shareToEdit: nil)
    }
    .sheet(item: $editingShare) { share in
      EditNetworkShareSheet(
        isPresented: Binding(
          get: { editingShare != nil },
          set: { if !$0 { editingShare = nil } }
        ), shareToEdit: share)
    }
    .alert(item: $errorAlert) { alert in
      Alert(
        title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK")))
    }
  }

  private func importMountedShares() {
    isImporting = true
    importMessage = nil
    networkManager.discoverManuallyMountedShares { shares in
      addMountedShares(shares) {
        isImporting = false
        networkManager.refreshMountStatus()
      }
    }
  }

  private func importDroppedURLs(_ urls: [URL]) -> Bool {
    let shares = urls.compactMap { networkManager.manuallyMountedShare(containing: $0) }
    let uniqueShares = Array(Set(shares))
    addMountedShares(uniqueShares) { networkManager.refreshMountStatus() }
    return !uniqueShares.isEmpty
  }

  /// Saves every share (without passwords) to a JSON file the user picks.
  private func exportShares() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = NetworkShareBackup.defaultFileName
    panel.message = NSLocalizedString(
      "Passwords are not exported. They stay in this Mac’s Keychain.",
      comment: "Network share export panel message")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try NetworkShareBackup.encode(persistence.networkShares).write(to: url, options: .atomic)
      importMessage = PluralizedString.format(
        "shares.backup.exported", persistence.networkShares.count)
      Log.persistence.info(
        "Exported \(persistence.networkShares.count, privacy: .public) network shares.")
    } catch {
      errorAlert = AppAlert(
        title: NSLocalizedString("Could Not Export Shares", comment: "Alert title"),
        message: error.localizedDescription, kind: .basic)
    }
  }

  /// Adds the shares of an exported file, skipping saved and invalid ones.
  private func importSharesFromFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let plan = try NetworkShareBackup.importPlan(
        from: Data(contentsOf: url), existing: persistence.networkShares,
        mountPoint: networkManager.configuredMountPoint(for:), volumeClaims: volumeClaims)
      persistence.addNetworkSharesIfNeeded(plan.shares)
      importMessage = NetworkShareBackup.resultMessage(for: plan)
      Log.persistence.info(
        "Imported \(plan.shares.count, privacy: .public) network shares from a file, skipped \(plan.skipped, privacy: .public)."
      )
      networkManager.refreshMountStatus()
    } catch {
      errorAlert = AppAlert(
        title: NSLocalizedString("Could Not Import Shares", comment: "Alert title"),
        message: (error as? NetworkShareBackup.ReadError)?.message ?? error.localizedDescription,
        kind: .basic)
    }
  }

  /// The saved volume custom mount points, which a new share must not reuse.
  private var volumeClaims: [MountPointClaims.Claim] {
    MountPointClaims.volumeClaims(persistence.customMountPoints)
  }

  /// Saves mounted shares (Import Mounted, a drop) that pass the share
  /// sheet's checks and says what was added or left out.
  private func addMountedShares(_ shares: [NetworkShare], then done: @escaping () -> Void) {
    let mountPoints = networkManager.mountPointsByShareID
    let servers = Dictionary(
      shares.map { ($0.id, $0.server) }, uniquingKeysWith: { first, _ in first })
    BonjourShareHosts.resolve(shares) { resolved in
      let plan = NetworkShareBackup.importPlan(
        candidates: resolved, existing: persistence.networkShares,
        mountPoint: networkManager.configuredMountPoint(for:), volumeClaims: volumeClaims)
      persistence.addNetworkSharesIfNeeded(plan.shares)
      // Finder's mount still names the Bonjour service, so claim it for the new share.
      for share in plan.shares where share.server != servers[share.id] {
        if let mountPoint = mountPoints[share.id] {
          networkManager.adopt(mountPoint, for: share)
        }
      }
      importMessage = NetworkShareBackup.mountedImportMessage(
        for: plan, discovered: shares.count)
      done()
    }
  }

  private var emptyStateView: some View {
    VStack(spacing: 16) {
      Spacer()

      ZStack {
        Circle()
          .fill(Color.blue.opacity(0.1))
          .frame(width: 72, height: 72)

        Image(systemName: "server.rack")
          .font(.system(size: 32))
          .foregroundStyle(.blue)
      }
      .accessibilityHidden(true)

      VStack(spacing: 4) {
        Text("No Network Shares Configured")
          .font(.headline)

        Text(
          "Add your SMB, NFS or AFP network shares here to mount them automatically or on demand."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
      }

      Button(action: { showingAddSheet = true }) {
        Label("Add Network Share", systemImage: "plus")
      }
      .buttonStyle(.bordered)
      .controlSize(.regular)

      Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding()
    .background(Color(nsColor: .controlBackgroundColor))
    .clipShape(.rect(cornerRadius: 10))
    .overlay(
      RoundedRectangle(cornerRadius: 10)
        .stroke(Color.primary.opacity(0.06), lineWidth: 1)
    )
  }
}
