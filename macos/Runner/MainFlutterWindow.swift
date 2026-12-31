import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let cleanupQueue = DispatchQueue(label: "com.fasylghana.praxis.trash")

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    let bounds = (screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1190, height: 840)
    let width = min(1150, max(500, bounds.width - 36))
    let height = min(780, max(380, bounds.height - 64))
    contentMinSize = NSSize(width: min(820, width), height: min(600, height))
    setContentSize(NSSize(width: width, height: height))
    center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    let channel = FlutterMethodChannel(
      name: "com.fasylghana.praxis/trash",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [queue = cleanupQueue] call, reply in
      guard call.method == "check" || call.method == "moveToTrash" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
            let path = args["path"] as? String,
            let expected = args["expectedBytes"] as? NSNumber,
            let protectedPaths = args["protectedPaths"] as? [String] else {
        reply(FlutterError(code: "invalid", message: "Missing cleanup details.", details: nil))
        return
      }
      let checkedAt = (args["scannedAt"] as? NSNumber)?.doubleValue
      let move = call.method == "moveToTrash"
      queue.async {
        do {
          try TrashPolicy.validateAndPerform(
            path, expected: expected.int64Value, protectedPaths: protectedPaths,
            scannedAt: checkedAt, move: move)
          DispatchQueue.main.async { reply(true) }
        } catch {
          let message = (error as? TrashPolicy.Refusal)?.reason ?? error.localizedDescription
          DispatchQueue.main.async {
            reply(FlutterError(code: "protected", message: message, details: nil))
          }
        }
      }
    }

    super.awakeFromNib()
  }
}

/// Enforce the boundary again in native code. No arbitrary delete or shell
/// commands are exposed on the channel, including when the Trash is unavailable.
private enum TrashPolicy {
  struct Refusal: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
  }

  private static let manager = FileManager.default
  private static let home = manager.homeDirectoryForCurrentUser.path
  private static let caches: [String: String] = [
    "Library/Developer/Xcode/DerivedData": "Xcode.app|/xcodebuild|XCBBuildService|swift-build",
    ".gradle/caches": "GradleDaemon|GradleWrapperMain|org.gradle.launcher|/gradle( |$)",
    ".dartServer/.analysis-driver": "analysis_server|dart language-server|dart.*language_server",
    "Library/Caches/com.operasoftware.OperaGX": "Opera GX.app",
    "Library/Caches/BraveSoftware": "Brave Browser.*.app",
    "Library/Caches/Google": "Google Chrome.*.app|Google Drive.app|Android Studio.app",
    "Library/Caches/com.spotify.client": "Spotify.app",
    "Library/Caches/com.openai.codex": "Codex.app|ChatGPT.app",
    "Library/Caches/com.microsoft.VSCode.ShipIt": "Visual Studio Code.app|Code Helper",
    "Library/Caches/Comet": "Comet.app",
    "Library/Caches/Homebrew": "/brew( |$)|brew.rb",
    "Library/Caches/CocoaPods": "/pod( |$)|cocoapods",
    "Library/Caches/pip": "/pip[0-9.]* |/python[0-9.]* -m pip",
    "Library/Caches/ms-playwright": "ms-playwright|playwright-core",
    "Library/Caches/electron": "electron/install.js|@electron/get",
  ]

  private static func cleanPath(_ path: String) -> Bool {
    path.hasPrefix("/") && !path.contains("\\") &&
      path.rangeOfCharacter(from: .controlCharacters) == nil &&
      path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
  }

  private static func identity(_ path: String) throws -> stat {
    // lstat each component, including the home itself. Standardizing a URL
    // before checking the raw input could mask traversal or symbolic links.
    var current = ""
    var info = stat()
    var userDevice: dev_t?
    for part in path.split(separator: "/") {
      current += "/" + part
      guard lstat(current, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
        throw Refusal("A folder disappeared or is a link. Scan again.")
      }
      if current == home { userDevice = info.st_dev }
      if let device = userDevice, device != info.st_dev {
        throw Refusal("Cleanup does not cross mounted volumes.")
      }
    }
    guard userDevice != nil, info.st_uid == getuid() else {
      throw Refusal("This folder is not owned by the current user.")
    }
    return info
  }

  /// Run only fixed system utilities. Drain stdout before waiting so a full
  /// pipe cannot block the app. No shell, administrator rights or login hooks.
  private static func run(_ program: String, _ args: [String]) throws -> (Int32, Data) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: program)
    process.arguments = args
    process.environment = [
      "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home, "LC_ALL": "C",
      "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0",
      "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
      "GIT_NO_LAZY_FETCH": "1",
    ]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    try process.run()
    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timeout)
    defer { timeout.cancel() }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationReason == .exit else {
      throw Refusal("Could not complete the safety check. Scan again.")
    }
    return (process.terminationStatus, data)
  }

  private static func verifyFlutter(_ path: String) throws {
    let suffix = path.hasSuffix("/build") ? "/build" : "/.dart_tool/flutter_build"
    let project = String(path.dropLast(suffix.count))
    let excluded = ["library", "applications", "node_modules", "vendor", "build",
                    "packages_cache", "platform-tools", "flutter", "sdk"]
    guard path.hasSuffix(suffix), project.hasPrefix(home + "/"),
          project.dropFirst(home.count + 1).split(separator: "/")
            .allSatisfy({ !$0.hasPrefix(".") && !excluded.contains($0.lowercased()) }) else {
      throw Refusal("Only verified Flutter build folders can be moved.")
    }
    let manifest = project + "/pubspec.yaml"
    var info = stat()
    guard lstat(manifest, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          info.st_size <= 1_048_576,
          let yaml = try? String(contentsOfFile: manifest, encoding: .utf8),
          yaml.range(of: #"(?m)^\s*sdk:\s*flutter\s*(?:#.*)?$"#, options: .regularExpression) != nil
    else { throw Refusal("Missing or invalid Flutter manifest.") }
    let relative = String(suffix.dropFirst()) + "/"
    let git = ["-C", project, "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null"]
    let ignore = try run("/usr/bin/git", git + ["check-ignore", "-q", "--", relative])
    let tracked = try run("/usr/bin/git", git + ["ls-files", "-z", "--", relative])
    guard ignore.0 == 0, tracked.0 == 0, tracked.1.isEmpty else {
      throw Refusal("Git must ignore this folder and have no tracked files inside it.")
    }
    let names = try manager.contentsOfDirectory(atPath: path)
    let output = suffix == "/build"
      ? ["app/intermediates", "app/outputs", "ios", "flutter_assets", "unit_test_assets",
         "test_cache", "web/flutter.js", "macos/Build", "native_assets"]
        .contains { manager.fileExists(atPath: path + "/" + $0) }
      : names.contains { $0.range(of: #"^[a-f0-9]{32}$"#, options: .regularExpression) != nil }
    guard output else { throw Refusal("No recognizable Flutter build outputs were found.") }
    let sourceNames = ["lib", "src", "sources", "test", "pubspec.lock", "readme.md",
                       "package.json", "package-lock.json", ".gitignore"]
    let unexpectedFiles = ["dart", "swift", "kt", "java", "py", "yaml", "md", "txt",
                           "doc", "docx", "xls", "xlsx", "pdf", "zip", "sql", "db"]
    if names.contains(where: { name in
      sourceNames.contains(name.lowercased()) ||
        (name != "dart_plugin_registrant.dart" &&
          unexpectedFiles.contains((name as NSString).pathExtension.lowercased()))
    }) {
      throw Refusal("Possible source files found. Review this folder in Finder.")
    }
    // Do not descend through any links. Protect nested projects and signing
    // credentials even when their surrounding directory is ignored by Git.
    var accessible = true
    guard let contents = manager.enumerator(
      at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil,
      options: [], errorHandler: { _, _ in accessible = false; return false }
    ) else { throw Refusal("Unable to verify build contents.") }
    let sensitive = [".git", ".svn", ".hg", ".env", "pubspec.yaml", "key.properties",
                     "id_rsa", "id_ed25519", ".ssh", "credentials.json"]
    let keys = ["jks", "keystore", "p12", "pfx", "pem", "key", "mobileprovision"]
    for case let item as URL in contents {
      let name = item.lastPathComponent.lowercased()
      if sensitive.contains(name) || name.hasPrefix(".env.") ||
          keys.contains(item.pathExtension.lowercased()) {
        throw Refusal("Possible project or signing files found. Review in Finder.")
      }
    }
    guard accessible else { throw Refusal("Some build contents could not be verified.") }
  }

  static func validateAndPerform(_ path: String, expected: Int64, protectedPaths: [String],
                                 scannedAt: Double?, move: Bool) throws {
    guard expected > 0, cleanPath(path), path.hasPrefix(home + "/") else {
      throw Refusal("Invalid cleanup target.")
    }
    let target = path.lowercased()
    for entry in protectedPaths {
      let p = entry.lowercased()
      guard cleanPath(entry), p != target, !p.hasPrefix(target + "/"),
            !target.hasPrefix(p + "/") else { throw Refusal("This folder is protected.") }
    }
    let before = try identity(path)
    if let scannedAt = scannedAt, Double(before.st_mtimespec.tv_sec) * 1000 > scannedAt {
      throw Refusal("This folder changed since the scan. Scan again.")
    }
    let relative = String(path.dropFirst(home.count + 1))
    let busyPattern: String
    if let pattern = caches[relative] {
      busyPattern = pattern
    } else {
      try verifyFlutter(path)
      busyPattern = "flutter_tools.snapshot (build|run|test|assemble)|/xcodebuild|GradleWrapperMain"
    }
    let markerNames = [".git", ".hg", ".svn", ".env", "pubspec.yaml", "package.json",
                       "key.properties", ".ssh"]
    let entries = try manager.contentsOfDirectory(atPath: path)
    guard !entries.isEmpty, !entries.contains(where: { markerNames.contains($0.lowercased()) }) else {
      throw Refusal("Empty folder or possible project data. Review in Finder.")
    }
    let size = try run("/usr/bin/du", ["-skx", path])
    guard size.0 == 0, let field = String(decoding: size.1, as: UTF8.self)
      .split(whereSeparator: { $0.isWhitespace }).first, let kib = Int64(field),
      expected % 1024 == 0, kib == expected / 1024 else {
      throw Refusal("Size changed or could not be verified. Scan again.")
    }
    let busy = try run("/usr/bin/pgrep", ["-u", String(getuid()), "-f", busyPattern])
    guard busy.0 == 1 else {
      throw Refusal("An associated app or build may be running. Quit it, then try again.")
    }
    let after = try identity(path)
    guard before.st_ino == after.st_ino, before.st_dev == after.st_dev,
          before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
          before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
      throw Refusal("The folder changed during verification. Scan again.")
    }
    if move {
      try manager.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }
  }
}
