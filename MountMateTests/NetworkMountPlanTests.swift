//  Created by homielab.com

import NetFS
import XCTest

@testable import MountMate

final class NetworkMountPlanTests: XCTestCase {
  private let share = NetworkShare(
    name: "Photos", server: "nas.local", sharePath: "photos", username: "",
    shareProtocol: .smb)

  // MARK: stalled mounts

  func testAutomaticMountAlwaysWaitsForStalledCall() {
    XCTAssertTrue(NetworkMountPlan.shouldBlock(stallAge: 0, userInitiated: false))
    XCTAssertTrue(
      NetworkMountPlan.shouldBlock(
        stallAge: NetworkMountPlan.stalledMountRetryAge * 10, userInitiated: false))
  }

  func testUserMountWaitsUntilStallIsOldEnough() {
    let age = NetworkMountPlan.stalledMountRetryAge
    XCTAssertTrue(NetworkMountPlan.shouldBlock(stallAge: age - 1, userInitiated: true))
    XCTAssertFalse(NetworkMountPlan.shouldBlock(stallAge: age, userInitiated: true))
    XCTAssertFalse(NetworkMountPlan.shouldBlock(stallAge: age + 60, userInitiated: true))
  }

  // MARK: one mount per server

  func testServerKeyGroupsSharesOfOneServer() {
    func key(_ server: String) -> String {
      NetworkMountPlan.serverKey(
        for: NetworkShare(
          name: "x", server: server, sharePath: "x", username: "", shareProtocol: .smb))
    }
    XCTAssertEqual(key("NAS.local"), key("nas.local."))
    XCTAssertEqual(key("nas.local:445"), key("user@nas.local"))
    XCTAssertEqual(key("[fd00::2]:445"), key("fd00::2"))
    XCTAssertNotEqual(key("nas.local"), key("backup.local"))
  }

  // MARK: preflight

  private func preflight(
    stallAge: TimeInterval? = nil, userInitiated: Bool = true,
    mountTable: [MountedNetworkShare]? = nil, existingMount: MountedNetworkShare? = nil,
    mountPoint: String = "/Users/me/mountmate/photos"
  ) -> NetworkMountPlan.Preflight {
    NetworkMountPlan.preflight(
      share: share, mountPoint: mountPoint, userInitiated: userInitiated,
      stallAge: stallAge, mountTable: mountTable, existingMount: existingMount)
  }

  func testEmptyPreflightProceeds() {
    XCTAssertEqual(preflight(), .proceed)
  }

  func testFreshStallBlocksEveryInitiator() {
    if case .blocked(let message) = preflight(stallAge: 5, userInitiated: false) {
      XCTAssertTrue(message.contains("Photos"))
    } else {
      XCTFail("a fresh stall must block")
    }
    if case .blocked(let message) = preflight(
      stallAge: NetworkMountPlan.stalledMountRetryAge - 1, userInitiated: true)
    {
      XCTAssertTrue(message.contains("still in progress"))
    } else {
      XCTFail("a young stall must block a user mount too")
    }
  }

  func testOldStallLetsTheUserThrough() {
    XCTAssertEqual(
      preflight(stallAge: NetworkMountPlan.stalledMountRetryAge, userInitiated: true),
      .proceed)
    // Automatic mounts wait no matter how old the stall is.
    if case .blocked = preflight(
      stallAge: NetworkMountPlan.stalledMountRetryAge * 10, userInitiated: false)
    {
    } else {
      XCTFail("an automatic mount must wait for a stalled call")
    }
  }

  func testAlreadyMountedComesBeforeTheOccupiedCheck() {
    guard
      let own = MountedNetworkShare(
        source: "smb://nas/photos", mountPoint: "/Volumes/photos", fileSystemType: "smbfs")
    else { return XCTFail("a valid smb mount parses") }
    XCTAssertEqual(preflight(existingMount: own), .alreadyMounted)
  }

  func testOccupiedMountPointIsBlockedWithTheRedactedSource() {
    guard
      let occupant = MountedNetworkShare(
        source: "smb://bob:secret@nas/other", mountPoint: "/Users/me/mountmate/photos",
        fileSystemType: "smbfs")
    else { return XCTFail("a valid smb mount parses") }
    if case .blocked(let message) = preflight(mountTable: [occupant]) {
      XCTAssertTrue(message.contains("bob:***@nas/other"), message)
    } else {
      XCTFail("an occupied mount point must block")
    }
  }

  // MARK: folder with the user's files

  private func occupiedBlock(_ entries: [String]?) -> String? {
    NetworkMountPlan.occupiedFolderBlock(
      share: share, mountPoint: "/Users/me/Documents", entries: entries)
  }

  func testEmptyFolderIsMountedOnto() {
    XCTAssertNil(occupiedBlock([]))
  }

  func testFolderWithOnlyDSStoreIsMountedOnto() {
    XCTAssertNil(occupiedBlock([".DS_Store"]))
  }

  func testFolderWithFilesIsBlockedWithAMessage() {
    let message = occupiedBlock([".DS_Store", "Report.pdf"])
    XCTAssertNotNil(message)
    XCTAssertTrue(message?.contains("Photos") == true, message ?? "")
    XCTAssertTrue(message?.contains("/Users/me/Documents") == true, message ?? "")
    XCTAssertNotNil(occupiedBlock([".hidden"]), "any other entry, hidden too, blocks")
  }

  func testUnreadableOrMissingFolderDoesNotBlock() {
    XCTAssertNil(occupiedBlock(nil))
  }

  func testFolderEntriesReadsAFolderAndIsNilOtherwise() throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("NetworkMountPlanTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    XCTAssertEqual(NetworkShareMounter.folderEntries(atPath: folder.path), [])
    let file = folder.appendingPathComponent("note.txt")
    try Data("x".utf8).write(to: file)
    XCTAssertEqual(NetworkShareMounter.folderEntries(atPath: folder.path), ["note.txt"])
    XCTAssertNil(NetworkShareMounter.folderEntries(atPath: file.path), "a file is not a folder")
    XCTAssertNil(
      NetworkShareMounter.folderEntries(atPath: folder.appendingPathComponent("missing").path))
  }

  // MARK: mount result to message and clean-up

  private func resolve(
    _ outcome: MountOutcome, userInitiated: Bool = true,
    isSuppressed: Bool = false
  ) -> MountResolution {
    NetworkMountPlan.resolution(
      for: outcome, share: share, userInitiated: userInitiated, isSuppressed: isSuppressed)
  }

  func testSuccessIsReportedWithoutMessageOrCleanUp() {
    XCTAssertEqual(
      resolve(.success),
      MountResolution(success: true, message: nil, cleanUpMountPoint: false, undoMount: false))
    // Suppression only matters for automatic mounts.
    XCTAssertTrue(resolve(.success, userInitiated: true, isSuppressed: true).success)
    XCTAssertTrue(resolve(.success, userInitiated: false, isSuppressed: false).success)
  }

  func testAutomaticMountEjectedMeanwhileIsUndone() {
    XCTAssertEqual(
      resolve(.success, userInitiated: false, isSuppressed: true),
      MountResolution(success: false, message: nil, cleanUpMountPoint: true, undoMount: true))
  }

  func testAdoptedMountSucceedsAndDropsOwnFolder() {
    XCTAssertEqual(
      resolve(.adopted),
      MountResolution(success: true, message: nil, cleanUpMountPoint: true, undoMount: false))
  }

  func testTimeoutKeepsFolderOnlyWhileCallMayComplete() {
    let pending = resolve(.timedOut(mayStillComplete: true))
    XCTAssertFalse(pending.success)
    XCTAssertFalse(pending.cleanUpMountPoint)
    XCTAssertEqual(pending.message, NetworkMountPlan.timeoutMessage(for: share))
    XCTAssertTrue(pending.message?.contains("Photos") == true)
    XCTAssertTrue(resolve(.timedOut(mayStillComplete: false)).cleanUpMountPoint)
  }

  func testAFPTimeoutMessageExplainsDeprecation() {
    let afpShare = NetworkShare(
      name: "TimeCapsule", server: "tc", sharePath: "backup", username: "user",
      shareProtocol: .afp)
    let msg = NetworkMountPlan.timeoutMessage(for: afpShare)
    XCTAssertTrue(msg.contains("TimeCapsule"))
    XCTAssertTrue(msg.contains("Apple has removed support for AFP"))
  }

  func testFailureCarriesItsMessage() {
    XCTAssertEqual(
      resolve(.failed("nope")),
      MountResolution(success: false, message: "nope", cleanUpMountPoint: true, undoMount: false))
  }

  // MARK: NFS failure message

  private let nfsShare = NetworkShare(
    name: "Export", server: "nas", sharePath: "export", username: "", shareProtocol: .nfs)

  func testNFSFailureWithoutStderrNamesTheExitCode() {
    XCTAssertEqual(
      NetworkMountPlan.nfsFailureMessage(
        stderr: "", executable: "/sbin/mount_nfs", exitCode: 2,
        share: nfsShare, mountPoint: "/mp"),
      "/sbin/mount_nfs exited with code 2.")
  }

  func testNFSFailureRedactsPasswords() {
    let message = NetworkMountPlan.nfsFailureMessage(
      stderr: "mount failed: smb://bob:secret@nas/share", executable: "/sbin/mount_nfs",
      exitCode: 1, share: nfsShare, mountPoint: "/mp")
    XCTAssertFalse(message.contains("secret"), message)
  }

  func testNFSPermissionFailureOutsideHomeGetsTheLocationGuidance() {
    for stderr in ["operation not permitted", "Permission denied", "not owner"] {
      let message = NetworkMountPlan.nfsFailureMessage(
        stderr: stderr, executable: "/sbin/mount_nfs", exitCode: 1,
        share: nfsShare, mountPoint: "/Volumes/export", homeDirectory: "/Users/me")
      XCTAssertTrue(message.contains("administrator privileges"), stderr)
    }
  }

  func testNFSPermissionFailureInsideHomeBlamesTheServerNotTheLocation() {
    for stderr in ["operation not permitted", "Permission denied", "not owner"] {
      let message = NetworkMountPlan.nfsFailureMessage(
        stderr: stderr, executable: "/sbin/mount_nfs", exitCode: 1,
        share: nfsShare, mountPoint: "/Users/me/mountmate/export", homeDirectory: "/Users/me")
      XCTAssertFalse(message.contains("administrator privileges"), stderr)
      XCTAssertTrue(message.contains("nas"), stderr)
      XCTAssertTrue(message.contains(stderr), stderr)
    }
  }

  func testRetryWithoutReservedPortOnlyOnOperationNotPermitted() {
    let prefix = "mount_nfs: can't mount /x from nas onto /mp: "
    XCTAssertTrue(
      NetworkMountPlan.shouldRetryNFSWithoutReservedPort(stderr: prefix + "Operation not permitted")
    )
    XCTAssertFalse(
      NetworkMountPlan.shouldRetryNFSWithoutReservedPort(stderr: prefix + "Permission denied"))
    XCTAssertFalse(
      NetworkMountPlan.shouldRetryNFSWithoutReservedPort(stderr: prefix + "Connection refused"))
  }

  func testNFSArgumentsWithoutReservedPort() {
    let plain = NetworkShare(
      name: "s", server: "nas", sharePath: "export", username: "", shareProtocol: .nfs)
    XCTAssertEqual(
      NetworkMountPlan.nfsArguments(share: plain, mountPoint: "/mp", reservedPort: false),
      ["nas:/export", "/mp"])
    let portReadOnly = NetworkShare(
      name: "s", server: "nas:2049", sharePath: "export", username: "", shareProtocol: .nfs,
      readOnly: true)
    XCTAssertEqual(
      NetworkMountPlan.nfsArguments(share: portReadOnly, mountPoint: "/mp", reservedPort: false),
      ["-o", "port=2049,rdonly", "nas:/export", "/mp"])
  }

  // MARK: mount point creation failure

  func testNoPermissionNamesTheAdministratorGuidance() {
    let message = NetworkMountPlan.mountPointCreationFailureMessage(
      error: NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError),
      mountPoint: "/Volumes/x", shareName: "Photos")
    XCTAssertTrue(message.contains("administrator privileges"), message)
    XCTAssertTrue(message.contains("/Volumes/x"))
    XCTAssertTrue(message.contains("Photos"))
    let missing = NetworkMountPlan.mountPointCreationFailureMessage(
      error: NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError),
      mountPoint: "/Volumes/x", shareName: "Photos")
    XCTAssertTrue(missing.contains("administrator privileges"))
  }

  func testOtherErrorsCarryTheSystemMessage() {
    let message = NetworkMountPlan.mountPointCreationFailureMessage(
      error: NSError(
        domain: "test", code: 7,
        userInfo: [
          NSLocalizedDescriptionKey: "disk full"
        ]),
      mountPoint: "/mp", shareName: "Photos")
    XCTAssertTrue(message.contains("Failed to create mount point"), message)
    XCTAssertTrue(message.contains("disk full"))
  }

  // MARK: NetFS options

  func testOpenOptionsShowNoUIAndAddGuestOnlyWhenAsked() {
    let plain = NetworkMountPlan.netFSOpenOptions(asGuest: false)
    XCTAssertEqual(plain[kNAUIOptionKey as String] as? String, kNAUIOptionNoUI as String)
    XCTAssertNil(plain[kNetFSUseGuestKey as String])

    let guest = NetworkMountPlan.netFSOpenOptions(asGuest: true)
    XCTAssertEqual(guest[kNetFSUseGuestKey as String] as? Bool, true)
  }

  func testMountOptionsPinTheFolderAndKeepTheOldFlags() {
    func flags(for proto: ShareProtocol) -> Int32 {
      let share = NetworkShare(
        name: "s", server: "nas", sharePath: "photos", username: "", shareProtocol: proto)
      let options = NetworkMountPlan.netFSMountOptions(for: share)
      XCTAssertEqual(options[kNetFSMountAtMountDirKey as String] as? Bool, true)
      XCTAssertEqual(options[kNetFSAllowSubMountsKey as String] as? Bool, true)
      return (options[kNetFSMountFlagsKey as String] as? NSNumber)?.int32Value ?? 0
    }
    XCTAssertEqual(flags(for: .afp), MNT_NOSUID | MNT_NODEV)
    XCTAssertEqual(flags(for: .smb), MNT_NOSUID | MNT_NODEV | MNT_UNKNOWNPERMISSIONS)
    XCTAssertEqual(flags(for: .nfs), MNT_NOSUID | MNT_NODEV)
  }

  func testMountOptionsLetNetFSCreateTheFolderForTheSystemDirectory() {
    let share = NetworkShare(
      name: "s", server: "nas", sharePath: "photos", username: "", shareProtocol: .smb)
    let options = NetworkMountPlan.netFSMountOptions(for: share, atMountDirectory: false)
    XCTAssertEqual(options[kNetFSMountAtMountDirKey as String] as? Bool, false)
    XCTAssertEqual(
      options[kNetFSMountFlagsKey as String] as? NSNumber,
      NetworkMountPlan.netFSMountOptions(for: share)[kNetFSMountFlagsKey as String] as? NSNumber)
  }

  func testRetryInVolumesOnlyAfterEPERMOutsideVolumes() {
    let home = "/Users/me/mountmate/Server Storage 1"
    XCTAssertTrue(
      NetworkMountPlan.shouldRetryInSystemMountDirectory(afterStatus: EPERM, mountPoint: home))
    XCTAssertTrue(
      NetworkMountPlan.shouldRetryInSystemMountDirectory(
        afterStatus: EPERM, mountPoint: "/Volumesextra/share"))
    for status in [EACCES, EAUTH, ENOENT, 0] {
      XCTAssertFalse(
        NetworkMountPlan.shouldRetryInSystemMountDirectory(afterStatus: status, mountPoint: home),
        "\(status)")
    }
    for path in ["/Volumes/share", "/volumes/share/", "/Volumes"] {
      XCTAssertFalse(
        NetworkMountPlan.shouldRetryInSystemMountDirectory(afterStatus: EPERM, mountPoint: path),
        path)
    }
  }

  func testMountOptionsAddReadOnlyOnlyForAReadOnlyShare() {
    func flags(_ proto: ShareProtocol, readOnly: Bool) -> Int32 {
      let share = NetworkShare(
        name: "s", server: "nas", sharePath: "backup", username: "", shareProtocol: proto,
        readOnly: readOnly)
      let options = NetworkMountPlan.netFSMountOptions(for: share)
      return (options[kNetFSMountFlagsKey as String] as? NSNumber)?.int32Value ?? 0
    }
    for proto in [ShareProtocol.smb, .afp] {
      XCTAssertEqual(flags(proto, readOnly: true) & MNT_RDONLY, MNT_RDONLY, "\(proto)")
      XCTAssertEqual(flags(proto, readOnly: false) & MNT_RDONLY, 0, "\(proto)")
      // Read-only adds the flag and keeps the others.
      XCTAssertEqual(flags(proto, readOnly: true), flags(proto, readOnly: false) | MNT_RDONLY)
    }
  }

  // MARK: NFS arguments

  func testNFSArgumentsUseTheCanonicalExportForm() {
    let share = NetworkShare(
      name: "s", server: "nas", sharePath: "export/data", username: "", shareProtocol: .nfs)
    XCTAssertEqual(
      NetworkMountPlan.nfsArguments(share: share, mountPoint: "/mp"),
      ["-o", "resvport", "nas:/export/data", "/mp"])
    let slashed = NetworkShare(
      name: "s", server: "nas", sharePath: "//export//", username: "", shareProtocol: .nfs)
    XCTAssertEqual(
      NetworkMountPlan.nfsArguments(share: slashed, mountPoint: "/mp"),
      ["-o", "resvport", "nas:/export", "/mp"])
  }

  func testNFSArgumentsBracketAnIPv6HostAndPassThePortAsAnOption() {
    func arguments(_ server: String) -> [String] {
      let share = NetworkShare(
        name: "s", server: server, sharePath: "export", username: "", shareProtocol: .nfs)
      return NetworkMountPlan.nfsArguments(share: share, mountPoint: "/mp")
    }
    XCTAssertEqual(arguments("fd00::2"), ["-o", "resvport", "[fd00::2]:/export", "/mp"])
    XCTAssertEqual(arguments("[fd00::2]"), ["-o", "resvport", "[fd00::2]:/export", "/mp"])
    XCTAssertEqual(
      arguments("[fd00::2]:2049"), ["-o", "resvport,port=2049", "[fd00::2]:/export", "/mp"])
    XCTAssertEqual(arguments("nas:2049"), ["-o", "resvport,port=2049", "nas:/export", "/mp"])
    XCTAssertEqual(
      arguments("192.168.1.5:2049"), ["-o", "resvport,port=2049", "192.168.1.5:/export", "/mp"])
  }

  func testNFSArgumentsMountReadOnlyOnlyForAReadOnlyShare() {
    func arguments(_ server: String, readOnly: Bool) -> [String] {
      let share = NetworkShare(
        name: "s", server: server, sharePath: "export", username: "", shareProtocol: .nfs,
        readOnly: readOnly)
      return NetworkMountPlan.nfsArguments(share: share, mountPoint: "/mp")
    }
    XCTAssertEqual(
      arguments("nas", readOnly: true), ["-o", "resvport,rdonly", "nas:/export", "/mp"])
    XCTAssertEqual(
      arguments("nas:2049", readOnly: true),
      ["-o", "resvport,port=2049,rdonly", "nas:/export", "/mp"])
    XCTAssertEqual(arguments("nas", readOnly: false), ["-o", "resvport", "nas:/export", "/mp"])
  }

  func testNFSArgumentsMountSoftWithTimeoutsOnlyForASoftMountShare() {
    func arguments(_ server: String, softMount: Bool, readOnly: Bool = false) -> [String] {
      let share = NetworkShare(
        name: "s", server: server, sharePath: "export", username: "", shareProtocol: .nfs,
        readOnly: readOnly, softMount: softMount)
      return NetworkMountPlan.nfsArguments(share: share, mountPoint: "/mp")
    }
    XCTAssertEqual(
      NetworkMountPlan.nfsSoftMountOptions,
      ["soft", "intr", "timeo=10", "retrans=3", "deadtimeout=30"])
    XCTAssertEqual(
      arguments("nas", softMount: true),
      ["-o", "resvport,soft,intr,timeo=10,retrans=3,deadtimeout=30", "nas:/export", "/mp"])
    XCTAssertEqual(
      arguments("nas:2049", softMount: true, readOnly: true),
      [
        "-o", "resvport,port=2049,rdonly,soft,intr,timeo=10,retrans=3,deadtimeout=30",
        "nas:/export", "/mp",
      ])
    XCTAssertEqual(arguments("nas", softMount: false), ["-o", "resvport", "nas:/export", "/mp"])
  }

  func testSoftMountDoesNotChangeThePreview() {
    let share = NetworkShare(
      name: "s", server: "nas:2049", sharePath: "export", username: "", shareProtocol: .nfs,
      softMount: true)
    XCTAssertEqual(NetworkMountPlan.connectionPreview(for: share), "nas:/export -o port=2049")
  }

  // MARK: Keychain failure

  func testKeychainFailureNamesTheShareAndStatus() {
    let message = NetworkMountPlan.keychainFailureMessage(for: share, status: -25291)
    XCTAssertTrue(message.contains("Photos"), message)
    XCTAssertTrue(message.contains("-25291"), message)
  }

  // MARK: finding the share's own mount

  private func mounted(
    _ source: String, _ mountPoint: String, _ type: String = "smbfs"
  ) -> MountedNetworkShare? {
    MountedNetworkShare(source: source, mountPoint: mountPoint, fileSystemType: type)
  }

  func testAtOurOwnFolderTheSharePathSuffices() {
    // Another server's share of the same name is on our folder only because
    // of a name collision; at our own folder only MountMate mounts, so the
    // protocol and share path are the identity.
    guard let collision = mounted("//other/photos", "/Users/me/mountmate/photos") else {
      return XCTFail("a valid smb mount parses")
    }
    XCTAssertEqual(
      NetworkMountPlan.mountOfSameShare(
        share, ownMountPoint: "/Users/me/mountmate/photos", mountTable: [collision]),
      collision)
  }

  func testElsewhereTheHostMustMatchToo() {
    guard let same = mounted("//nas/photos", "/Volumes/photos"),
      let foreign = mounted("//other/photos", "/Volumes/elsewhere")
    else { return XCTFail("a valid smb mount parses") }
    XCTAssertEqual(
      NetworkMountPlan.mountOfSameShare(
        share, ownMountPoint: "/Users/me/mountmate/photos", mountTable: [same, foreign]),
      same)
    XCTAssertNil(
      NetworkMountPlan.mountOfSameShare(
        share, ownMountPoint: "/Users/me/mountmate/photos", mountTable: [foreign]))
    // An unreadable mount table links nothing.
    XCTAssertNil(
      NetworkMountPlan.mountOfSameShare(
        share, ownMountPoint: "/Users/me/mountmate/photos", mountTable: nil))
  }

  // MARK: unmount failures

  private func failure(stderr: String, code: Int32? = 1, timedOut: Bool = false)
    -> NetworkMountPlan.UnmountFailure
  {
    NetworkMountPlan.unmountFailure(
      for: ProcessResult(stdout: "", stderr: stderr, exitCode: code, timedOut: timedOut),
      shareName: "Photos", localize: { $0 })
  }

  func testBusyShareCanBeForced() {
    let result = failure(stderr: "umount: /Volumes/Photos: Resource busy")
    XCTAssertTrue(result.canForce)
    XCTAssertEqual(result.message, "“Photos” is busy: a file on it is still in use.")
  }

  func testTimedOutUnmountCanBeForced() {
    let result = failure(stderr: "", code: nil, timedOut: true)
    XCTAssertTrue(result.canForce)
    XCTAssertEqual(result.message, "Unmounting “Photos” timed out.")
  }

  func testEmptyStderrMessageHasExitCode() {
    let result = failure(stderr: "", code: 64)
    XCTAssertTrue(result.canForce)
    XCTAssertEqual(result.message, "Could not unmount “Photos” (code 64).")
  }

  func testNotMountedCannotBeForced() {
    let result = failure(stderr: "umount: /Volumes/Photos: not currently mounted")
    XCTAssertFalse(result.canForce)
    XCTAssertEqual(result.message, "“Photos” is no longer mounted.")
  }

  func testOtherErrorKeepsDetailAndCanBeForced() {
    let result = failure(stderr: "umount: Input/output error")
    XCTAssertTrue(result.canForce)
    XCTAssertEqual(result.message, "Could not unmount “Photos”: umount: Input/output error")
  }

  // MARK: - connectionURL host and port

  func testConnectionURLSetsPortFromPastedServer() throws {
    let parts = NetworkShare.cleanedServerInput("smb://admin@nas:445/Public")
    let share = NetworkShare(
      name: "Public", server: parts.server, sharePath: parts.sharePath,
      username: parts.username)
    let url = try XCTUnwrap(NetworkMountPlan.connectionURL(for: share))
    XCTAssertEqual(url.host, "nas")
    XCTAssertEqual(url.port, 445)
    XCTAssertEqual(url.absoluteString, "smb://nas:445/Public")
  }

  func testConnectionURLDropsUserSavedInServerField() throws {
    let share = NetworkShare(
      name: "Public", server: "admin@nas:445", sharePath: "Public", username: "admin")
    let url = try XCTUnwrap(NetworkMountPlan.connectionURL(for: share))
    XCTAssertEqual(url.absoluteString, "smb://nas:445/Public")
  }

  func testConnectionURLBracketsIPv6Hosts() throws {
    let bare = NetworkShare(name: "P", server: "fe80::1", sharePath: "P", username: "")
    XCTAssertEqual(
      try XCTUnwrap(NetworkMountPlan.connectionURL(for: bare)).absoluteString,
      "smb://[fe80::1]/P")
    let withPort = NetworkShare(
      name: "P", server: "[fe80::1]:445", sharePath: "P", username: "",
      shareProtocol: .afp)
    let url = try XCTUnwrap(NetworkMountPlan.connectionURL(for: withPort))
    XCTAssertEqual(url.absoluteString, "afp://[fe80::1]:445/P")
    XCTAssertEqual(url.port, 445)
  }

  /// A link-local zone is kept: written `%25en0` in the URL (RFC 6874), which
  /// CFURL (and so NetFS) reads back as `fe80::1%en0`. Typed `%en0` or pasted
  /// `%25en0`, the result is the same; NFS gets the plain zone.
  func testIPv6ZoneIsEncodedOnceInTheURL() throws {
    for server in ["fe80::1%en0", "[fe80::1%en0]", "[fe80::1%25en0]", "fe80::1%25en0"] {
      let share = NetworkShare(name: "P", server: server, sharePath: "P", username: "")
      let url = try XCTUnwrap(NetworkMountPlan.connectionURL(for: share), server)
      XCTAssertEqual(url.absoluteString, "smb://[fe80::1%25en0]/P", server)
      XCTAssertEqual(CFURLCopyHostName(url as CFURL) as String?, "fe80::1%en0", server)
    }
    let nfs = NetworkShare(
      name: "P", server: "[fe80::1%25en0]:2050", sharePath: "export", username: "",
      shareProtocol: .nfs)
    XCTAssertEqual(
      NetworkMountPlan.nfsArguments(share: nfs, mountPoint: "/m"),
      ["-o", "resvport,port=2050", "[fe80::1%en0]:/export", "/m"])
  }
}
