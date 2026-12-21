import AppKit

/// Параметры запуска.
/// - `--selftest` — самопроверка во временной папке данных, без системных хоткеев; код выхода 0/1.
/// - `--data-dir <путь>` — другая папка данных.
/// - `--language-data [коды]` — не приложение, а его помощник (`LanguageDataHelper`).
struct LaunchOptions {
    var selfTest = false
    var dataDirectory: URL?

    static func parse(_ args: [String]) -> LaunchOptions {
        var o = LaunchOptions()
        o.selfTest = args.contains("--selftest")
        if let i = args.firstIndex(of: "--data-dir"), i + 1 < args.count {
            o.dataDirectory = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        } else if o.selfTest {
            o.dataDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("memka-selftest-\(UUID().uuidString)", isDirectory: true)
        }
        return o
    }
}

if let i = CommandLine.arguments.firstIndex(of: LanguageDataHelper.argument) {
    LanguageDataHelper.run(Array(CommandLine.arguments[(i + 1)...]))
}

let options = LaunchOptions.parse(CommandLine.arguments)

// Одна копия приложения: две писали бы в один data.json и обе слушали хоткей.
if !options.selfTest, let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) {
    Log.write("another instance is running — exiting")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate(options: options)
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
