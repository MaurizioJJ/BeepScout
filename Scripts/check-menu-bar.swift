import AppKit

let apps = NSRunningApplication.runningApplications(
  withBundleIdentifier: "io.github.mauriziojj.beepscout")
guard !apps.isEmpty else {
  fputs("FAIL: BeepScout is not running; launch the installed app first.\n", stderr)
  exit(1)
}
for app in apps {
  guard app.activationPolicy == .accessory else {
    fputs(
      "FAIL: BeepScout has activation policy \(app.activationPolicy.rawValue); expected accessory (1).\n",
      stderr)
    exit(1)
  }
}
print("PASS: running BeepScout uses accessory policy (no Dock or app-switcher icon).")
