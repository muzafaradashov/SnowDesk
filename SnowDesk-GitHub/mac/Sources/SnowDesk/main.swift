import AppKit

// All copies share the desktop and snowman store. Keep the lock until process exit.
let lockPath = FileManager.default.temporaryDirectory.appendingPathComponent("local.snowdesk.overlay.lock")
let lockFile = open(lockPath.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
if lockFile >= 0, flock(lockFile, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK {
    exit(EXIT_SUCCESS)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
