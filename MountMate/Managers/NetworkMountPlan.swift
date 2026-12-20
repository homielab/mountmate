//  Created by homielab.com

import Foundation
import NetFS

/// What the protocol-specific mount step reported.
enum MountOutcome: Equatable {
  case success
  /// `mayStillComplete`: the mount call is still running in the background
  /// and may yet mount the share, so the mount point must be left alone.
  case timedOut(mayStillComplete: Bool)
  /// NetFS reported the share as already mounted, and the mount table
  /// showed it under another form of the server name; that mount was
  /// adopted as this share's. Our own (unused) folder can be cleaned up.
  case adopted
  /// A user-readable error message, and the NetFS / errno status when the
  /// mount went through NetFS (nil for NFS and failures before the call).
  case failed(String, status: Int32? = nil)
}

/// What to do once the protocol-specific mount step has finished: the result
/// handed to the waiting callers and whether the mount point folder MountMate
/// created is removed or the mount is undone.
struct MountResolution: Equatable {
  let success: Bool
  let message: String?
  /// Remove the mount point folder MountMate created for this attempt.
  let cleanUpMountPoint: Bool
  /// Unmount again: an automatic mount landed after the user ejected the share.
  let undoMount: Bool
}

/// Whether a mount attempt may start and how its result is reported. Pure
/// decisions around mounting a saved network share — no I/O — so every branch
/// is unit-tested (`NetworkMountPlanTests`). The I/O lives in
/// `NetworkShareMounter`.
enum NetworkMountPlan {
  /// After this long, a user-initiated mount may start even though an
  /// earlier NetFS call for the share never returned (it may never). Keep-
  /// alive keeps waiting, so automatic mounts never run concurrently.
  static let stalledMountRetryAge: TimeInterval = 150

  /// Whether a mount attempt must fail fast because an earlier NetFS call for
  /// the share has been stalled for `stallAge` seconds. Automatic mounts
  /// always wait; the user may retry once the stall is old enough.
  static func shouldBlock(stallAge: TimeInterval, userInitiated: Bool) -> Bool {
    !(userInitiated && stallAge >= stalledMountRetryAge)
  }

  /// How a failed `umount` is reported and whether `umount -f` is worth
  /// offering (the user still has to confirm it).
  struct UnmountFailure: Equatable {
    let message: String
    let canForce: Bool
  }

  /// Turns a failed `umount` into a translated message. Busy shares, timeouts
  /// and unknown errors can be forced; a share that is not mounted any more
  /// cannot. `localize` is injectable so tests do not depend on the system
  /// language.
  static func unmountFailure(
    for result: ProcessResult,
    shareName: String,
    localize: (String) -> String = { NSLocalizedString($0, comment: "Network share unmount error") }
  ) -> UnmountFailure {
    if result.timedOut {
      return UnmountFailure(
        message: String(format: localize("Unmounting “%@” timed out."), shareName), canForce: true)
    }
    let stderr = result.stderr.lowercased()
    if stderr.contains("not currently mounted") || stderr.contains("not a mount point")
      || stderr.contains("not mounted")
    {
      return UnmountFailure(
        message: String(format: localize("“%@” is no longer mounted."), shareName),
        canForce: false)
    }
    if stderr.contains("busy") {
      return UnmountFailure(
        message: String(
          format: localize("“%@” is busy: a file on it is still in use."), shareName),
        canForce: true)
    }
    if result.stderr.isEmpty {
      return UnmountFailure(
        message: String(
          format: localize("Could not unmount “%@” (code %d)."), shareName,
          Int(result.exitCode ?? -1)),
        canForce: true)
    }
    return UnmountFailure(
      message: String(
        format: localize("Could not unmount “%@”: %@"), shareName, result.stderr),
      canForce: true)
  }

  /// NetFS has no timeout of its own and can block for a long time on an
  /// unreachable server. The mount is abandoned (reported as timed out)
  /// after this long so the UI and keep-alive sweeps never get stuck.
  static let netFSMountTimeout: TimeInterval = 30

  /// The server a NetFS mount talks to, for running one mount per server at a
  /// time: concurrent NetFS mounts to the same SMB server can deadlock
  /// macOS's NetAuthSysAgent for the whole session (GitHub #82). Host only,
  /// case-insensitive, without a trailing dot; the port and the user are
  /// ignored, so every share on one machine waits for the others.
  static func serverKey(for share: NetworkShare) -> String {
    var host = NetworkShare.hostAndPort(fromServer: share.server).host.lowercased()
    while host.hasSuffix(".") { host.removeLast() }
    return host
  }

  /// How long a NetFS call that timed out keeps its server held, while it
  /// may still finish: the next share of that server waits instead of
  /// running alongside it (a slow disk can take just over the timeout).
  static let lateMountServerHold: TimeInterval = 60

  /// A NetFS call that outlived its timeout and still runs in the background.
  struct StalledMount: Equatable {
    let since: Date
    let token: UUID
  }

  /// Why a mount attempt cannot proceed. `stallAge` is the age of an earlier
  /// NetFS call that never returned (nil when none is stalled),
  /// `existingMount` the share's own mount found in the kernel mount table.
  enum Preflight: Equatable {
    case proceed
    case alreadyMounted
    case blocked(message: String)
  }

  /// The checks `NetworkShareMounter` runs before starting a protocol mount:
  /// a stalled earlier call, the share already mounted, and the target folder
  /// occupied by a different share (never mounted on top of).
  static func preflight(
    share: NetworkShare, mountPoint: String, userInitiated: Bool,
    stallAge: TimeInterval?, mountTable: [MountedNetworkShare]?,
    existingMount: MountedNetworkShare?
  ) -> Preflight {
    if let stallAge {
      guard !shouldBlock(stallAge: stallAge, userInitiated: userInitiated) else {
        return .blocked(
          message: String(
            format: NSLocalizedString(
              "A previous connection attempt to “%@” is still in progress.",
              comment: "Network share mount error"),
            share.name))
      }
    }
    if existingMount != nil { return .alreadyMounted }
    // Our target folder may be occupied by a DIFFERENT share (e.g. two saved
    // shares with the same name). Never report that as success, and never
    // mount on top of it.
    if let occupant = mountTable?.first(where: {
      NetworkMountTable.samePath($0.mountPoint, mountPoint)
    }) {
      return .blocked(
        message: String(
          format: NSLocalizedString(
            "“%@” cannot be mounted at “%@” because another share (%@) is already mounted there.",
            comment: "Network share mount error: mount point used by another share"),
          share.name, mountPoint, redactingURLPasswords(occupant.source)))
    }
    return .proceed
  }

  /// Why a share must not be mounted onto an existing folder: mounting on
  /// top of a folder that holds files (e.g. a custom mount point set to
  /// ~/Documents) hides them until the share is unmounted, which looks like
  /// data loss. `entries` is the folder's listing, nil when the folder does
  /// not exist or could not be read in time; then the mount goes ahead as
  /// before. An empty folder (a leftover mount point) or one holding only
  /// Finder's .DS_Store is fine.
  static func occupiedFolderBlock(
    share: NetworkShare, mountPoint: String, entries: [String]?
  ) -> String? {
    guard let entries, entries.contains(where: { $0 != ".DS_Store" }) else { return nil }
    return String(
      format: NSLocalizedString(
        "“%1$@” was not mounted at “%2$@” because that folder is not empty: mounting there would hide its files until the share is unmounted. Choose an empty folder as the mount point.",
        comment: "Network share mount error: 1 = share name, 2 = mount point path"),
      share.name, mountPoint)
  }

  /// Turns the result of the protocol-specific step into what the callers
  /// hear and which clean-up follows. An automatic mount that succeeded
  /// although the user ejected the share meanwhile (`isSuppressed`) is
  /// undone and reported as not mounted, without a message. A timeout leaves
  /// the folder alone while the call may still complete.
  static func resolution(
    for outcome: MountOutcome, share: NetworkShare, userInitiated: Bool, isSuppressed: Bool
  ) -> MountResolution {
    switch outcome {
    case .success:
      if !userInitiated && isSuppressed {
        return MountResolution(
          success: false, message: nil, cleanUpMountPoint: true, undoMount: true)
      }
      return MountResolution(
        success: true, message: nil, cleanUpMountPoint: false, undoMount: false)
    case .adopted:
      return MountResolution(success: true, message: nil, cleanUpMountPoint: true, undoMount: false)
    case .timedOut(let mayStillComplete):
      return MountResolution(
        success: false, message: timeoutMessage(for: share),
        cleanUpMountPoint: !mayStillComplete, undoMount: false)
    case .failed(let message, _):
      return MountResolution(
        success: false, message: message, cleanUpMountPoint: true, undoMount: false)
    }
  }

  static func timeoutMessage(for share: NetworkShare) -> String {
    let base = String(
      format: NSLocalizedString(
        "Mounting “%@” timed out. Check that the server is reachable and try again.",
        comment: "Network share mount error"),
      share.name)
    if share.shareProtocol.isDeprecated {
      let hint = NSLocalizedString(
        "Apple has removed support for AFP in modern macOS versions. Consider switching this share to SMB or NFS.",
        comment: "Deprecated share protocol hint")
      return "\(base)\n\n\(hint)"
    }
    return base
  }

  /// Builds the protocol-specific connection URL for a share. A password is
  /// never embedded; NetFS receives it separately. `user`, when given, goes
  /// into the URL's (percent-encoded) user component.
  ///
  /// - SMB: `smb://[user@]server/share`
  /// - AFP: `afp://server/share`
  /// - NFS: `nfs://server/export/path`
  /// - WebDAV: `https://server[:port]/path` (`http://` without TLS)
  static func connectionURL(for share: NetworkShare, user: String? = nil) -> URL? {
    var urlComponents = URLComponents()
    urlComponents.scheme = share.urlScheme
    urlComponents.user = user
    // `admin@nas:445` or `[fe80::1]` in the server field: the host alone
    // goes in `host` (IPv6 in brackets, or the URL is nil), the port apart.
    let address = NetworkShare.hostAndPort(fromServer: share.server)
    urlComponents.host = address.host.contains(":") ? "[\(address.host)]" : address.host
    urlComponents.port = address.port
    urlComponents.path = "/\(share.sharePath)"
    return urlComponents.url
  }

  /// What the share sheet shows as "Preview": the address MountMate really
  /// connects to. SMB/AFP: the NetFS URL (`connectionURL`, with a domain
  /// login in its user part as it is sent); NFS: the `server:/export` target
  /// `mount_nfs` gets, plus `-o port=N` when the server field has a port.
  /// Empty fields show the placeholders "server" and "share".
  static func connectionPreview(for share: NetworkShare) -> String {
    var share = share
    if share.server.isEmpty { share.server = "server" }
    if share.sharePath.isEmpty { share.sharePath = "share" }
    if share.shareProtocol == .nfs {
      let arguments = nfsArguments(share: share, mountPoint: "")
      let port = arguments[1].split(separator: ",").first { $0.hasPrefix("port=") }
      return port.map { "\(arguments[2]) -o \($0)" } ?? arguments[2]
    }
    let user = netFSUserPlacement(for: share).urlUser
    return connectionURL(for: share, user: user)?.absoluteString
      ?? "\(share.urlScheme)://\(share.server)/\(share.sharePath)"
  }

  /// The address a saved share shows in the Settings list: the same as
  /// `connectionPreview`, but SMB/AFP shares show their saved username in the
  /// URL user part (never a password). NFS has no username.
  static func listAddress(for share: NetworkShare) -> String {
    guard share.shareProtocol != .nfs, !share.username.isEmpty,
      netFSUserPlacement(for: share).urlUser == nil,
      let url = connectionURL(for: share, user: share.username)
    else { return connectionPreview(for: share) }
    return url.absoluteString
  }

  /// Where the SMB/AFP username goes: (URL user component, `user` argument).
  ///
  /// Domain logins ("DOMAIN;user", or "DOMAIN\user" in Windows notation) go
  /// into the SMB URL's user component (with no password, which is passed
  /// separately): that is where mount_smbfs used to read them, so smbfs
  /// splits domain and user exactly as before; NetFS uses the URL's user name
  /// when the `user` argument is NULL. Every other name, including
  /// "user@domain.com", is passed as the plain `user` argument: in a URL "@"
  /// would be percent-encoded, and whether every NetFS/smbfs path decodes it
  /// again is not documented, so the raw argument is the safe choice.
  static func netFSUserPlacement(for share: NetworkShare) -> (urlUser: String?, user: String?) {
    guard share.shareProtocol.supportsUserCredentials, !share.username.isEmpty else {
      return (nil, nil)
    }
    let username = share.username
    if share.shareProtocol == .smb && (username.contains(";") || username.contains("\\")) {
      return (username.replacingOccurrences(of: "\\", with: ";"), nil)
    }
    return (nil, username)
  }

  /// Whether a mount without a username should be retried as guest after the
  /// default-credentials attempt returned `status`. NetFS reports "needs
  /// credentials" under several codes, so retry on any failure except those
  /// that guest access cannot fix.
  static func shouldRetryAsGuest(afterStatus status: Int32) -> Bool {
    switch status {
    case 0, ETIMEDOUT, ENOENT, EEXIST, EBUSY,
      -5998,  // ENETFSNOSHARESAVAIL
      EHOSTUNREACH, EHOSTDOWN, ENETUNREACH, ENETDOWN, ECONNREFUSED:
      return false
    default:
      return true
    }
  }

  /// Where the system mounts network shares itself (Finder's location).
  static let systemMountDirectory = "/Volumes"

  /// Whether a NetFS mount that returned `status` is worth one more try with
  /// NetFS creating the folder in /Volumes. Some macOS versions (seen on
  /// Sonoma 14.8) refuse a mount without UI to a folder outside /Volumes
  /// with EPERM before contacting the server; the system log then says
  /// "not under /Volumes and NoUI is explicitly set - rejecting".
  static func shouldRetryInSystemMountDirectory(afterStatus status: Int32, mountPoint: String)
    -> Bool
  {
    guard status == EPERM else { return false }
    let path = (mountPoint as NSString).standardizingPath.lowercased()
    let directory = systemMountDirectory.lowercased()
    return path != directory && !path.hasPrefix(directory + "/")
  }

  /// The user-readable failure for a Keychain read that failed: MountMate
  /// never falls back to an empty password, which would turn a Keychain
  /// problem into a confusing authentication failure (or a guest connection).
  static func keychainFailureMessage(for share: NetworkShare, status: Int32) -> String {
    String(
      format: NSLocalizedString(
        "MountMate could not read the saved password for “%@” from the Keychain (error %d).",
        comment: "Network share mount error: keychain read failed"),
      share.name, status)
  }

  /// The `mount_nfs` arguments for a share: the canonical `server:/export`
  /// form, on `resvport` unless `reservedPort` is false (see
  /// `shouldRetryNFSWithoutReservedPort`). The server field may hold a port
  /// or an IPv6 host (`nas:2049`, `fd00::2`, `[fd00::2]:2049`), which
  /// `mount_nfs` cannot take raw: the colons would be read as the host/path
  /// separator. The host goes
  /// in front of `:/export`, an IPv6 one in brackets (`[fd00::2]:/export`, as
  /// mount_nfs parses it), and the port becomes the `port=N` option
  /// (`man mount_nfs`: "Connect to an NFS server at the given port number").
  /// A read-only share adds `rdonly` (`man mount`), a soft-mount share
  /// `nfsSoftMountOptions`.
  static func nfsArguments(
    share: NetworkShare, mountPoint: String, reservedPort: Bool = true
  ) -> [String] {
    let exportPath =
      "/"
      + share.sharePath.trimmingCharacters(
        in: CharacterSet(charactersIn: "/"))
    let address = NetworkShare.hostAndPort(fromServer: share.server)
    let host = address.host.contains(":") ? "[\(address.host)]" : address.host
    var options: [String] = reservedPort ? ["resvport"] : []
    if let port = address.port {
      options.append("port=\(port)")
    }
    if share.readOnly {
      options.append("rdonly")
    }
    if share.softMount {
      options += nfsSoftMountOptions
    }
    let target = "\(host):\(exportPath)"
    if options.isEmpty { return [target, mountPoint] }
    return ["-o", options.joined(separator: ","), target, mountPoint]
  }

  /// Whether a failed `mount_nfs` run with `resvport` is worth one more try
  /// without it: macOS 27 refuses a reserved port to a non-root `mount_nfs`
  /// with EPERM ("Operation not permitted") before contacting the server.
  static func shouldRetryNFSWithoutReservedPort(stderr: String) -> Bool {
    stderr.lowercased().contains("operation not permitted")
  }

  /// `mount_nfs` options for a share that must not hang on a dead server
  /// (`man mount_nfs`): `soft` makes file calls fail after `retrans`
  /// retransmissions instead of retrying forever; `intr` lets a stuck call
  /// be interrupted; `timeo` is the first retransmit timeout in tenths of a
  /// second (1 s); `deadtimeout` marks a mount still unresponsive after
  /// that many seconds as dead, so the system unmounts it (Keep Alive
  /// mounts it again once the server is back).
  static let nfsSoftMountOptions = ["soft", "intr", "timeo=10", "retrans=3", "deadtimeout=30"]

  /// After NetFS reports the share as already mounted (EEXIST) or our folder
  /// as busy (EBUSY), finds the mount that is this share. At our own folder,
  /// where only MountMate mounts, the same protocol and share path suffice
  /// (the host may be spelled differently). Elsewhere the host must be
  /// equivalent too (case, trailing dot, Bonjour/.local forms, same literal
  /// IP), so another server's "public" share is never linked.
  static func mountOfSameShare(
    _ share: NetworkShare, ownMountPoint: String, mountTable: [MountedNetworkShare]?
  ) -> MountedNetworkShare? {
    guard let mountTable else { return nil }
    if let atOurFolder = mountTable.first(where: {
      NetworkMountTable.samePath($0.mountPoint, ownMountPoint)
        && NetworkMountTable.hasSameSharePath($0, share)
    }) {
      return atOurFolder
    }
    return mountTable.first(where: {
      $0.matches(share) && NetworkMountTable.hasSameSharePath($0, share)
    })
  }

  /// The user-readable failure for an NFS `mount_nfs` run: the sanitized
  /// stderr (or the bare exit code), with permission failures getting the
  /// mount-location guidance outside the home folder and the server-refusal
  /// guidance inside it.
  static func nfsFailureMessage(
    stderr: String, executable: String, exitCode: Int32?,
    share: NetworkShare, mountPoint: String,
    homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
  ) -> String {
    let rawError =
      stderr.isEmpty
      ? "\(executable) exited with code \(exitCode ?? -1)."
      : stderr
    let sanitized = redactingURLPasswords(rawError)
    // Detect permission-related mount failures
    let lower = sanitized.lowercased()
    if lower.contains("permission denied") || lower.contains("operation not permitted")
      || lower.contains("not owner")
    {
      if !mountPoint.hasPrefix(homeDirectory + "/") {
        return NetworkMountManager.mountLocationPermissionMessage(
          share: share, mountPoint: mountPoint)
      }
      return String(
        format: NSLocalizedString(
          "The NFS server “%2$@” refused to mount “%1$@” for this Mac.\n\nCheck that the export allows this Mac’s IP address. If the server only accepts privileged ports, allow other ports too: add “insecure” to the export on Linux, or turn on “Allow connections from non-privileged ports” on Synology.",
          comment: "Network share mount error: NFS server refused the mount"),
        share.name, share.server) + "\n\n" + sanitized
    }
    return sanitized
  }

  /// The user-readable failure for the mount point folder that could not be
  /// created: administrator guidance where the location demands privileges
  /// (or the path is gone), the system error otherwise.
  static func mountPointCreationFailureMessage(
    error: Error, mountPoint: String, shareName: String
  ) -> String {
    let nsError = error as NSError
    if nsError.domain == NSCocoaErrorDomain
      && (nsError.code == NSFileWriteNoPermissionError || nsError.code == NSFileNoSuchFileError)
    {
      return String(
        format: NSLocalizedString(
          "Cannot create mount point at “%1$@”.\n\nThis location requires administrator privileges. Please use a path within your home folder (e.g., ~/mountmate/%2$@) or leave the Custom Mount Point empty to use the default location.",
          comment: "Network share mount error: 1 = mount point path, 2 = share name"),
        mountPoint, shareName)
    }
    return String(
      format: NSLocalizedString(
        "Failed to create mount point at “%1$@”: %2$@",
        comment: "Network share mount error: 1 = mount point path, 2 = system error"),
      mountPoint, error.localizedDescription)
  }

  /// The NetFS open options: never any NetFS UI (a menu-bar app must not pop
  /// authentication dialogs or share pickers; MountMate reports failures
  /// itself), guest access when asked.
  static func netFSOpenOptions(asGuest: Bool) -> NSMutableDictionary {
    let openOptions = NSMutableDictionary()
    openOptions[kNAUIOptionKey as String] = kNAUIOptionNoUI as String
    if asGuest {
      openOptions[kNetFSUseGuestKey as String] = true
    }
    return openOptions
  }

  /// The NetFS mount options: mount exactly at the requested folder instead
  /// of a NetFS-created subfolder, allow share paths that name a folder
  /// inside the share ("share/sub"), and the same flags the previous
  /// `mount_smbfs -o noowners,nosuid` mounts had (MNT_UNKNOWNPERMISSIONS is
  /// MNT_IGNORE_OWNERSHIP, "noowners"), plus MNT_RDONLY for a read-only
  /// share.
  ///
  /// `atMountDirectory` false lets NetFS create the folder inside the
  /// directory it is given (`/Volumes/<share>`, as Finder does).
  static func netFSMountOptions(for share: NetworkShare, atMountDirectory: Bool = true)
    -> NSMutableDictionary
  {
    let mountOptions = NSMutableDictionary()
    mountOptions[kNetFSMountAtMountDirKey as String] = atMountDirectory
    mountOptions[kNetFSAllowSubMountsKey as String] = true
    var flags = MNT_NOSUID | MNT_NODEV
    if share.shareProtocol == .smb {
      flags |= MNT_UNKNOWNPERMISSIONS
    }
    if share.readOnly {
      flags |= MNT_RDONLY
    }
    mountOptions[kNetFSMountFlagsKey as String] = NSNumber(value: flags)
    return mountOptions
  }
}
