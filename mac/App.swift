// T3 Usage Monitor Widget for Mac: a small window around widget.sh, which does the work.
import AppKit
import SwiftUI

let appName = "T3 Usage Monitor Widget"

struct ScriptResult {
  let status: Int32
  let output: String
}

func runScript(_ arguments: [String]) async -> ScriptResult {
  await Task.detached {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [Bundle.main.path(forResource: "widget", ofType: "sh")!] + arguments
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch {
      return ScriptResult(status: 1, output: error.localizedDescription)
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return ScriptResult(status: process.terminationStatus, output: text)
  }.value
}

/// The blurred desktop behind the window.
struct Backdrop: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .underWindowBackground
    view.blendingMode = .behindWindow
    view.state = .active
    return view
  }
  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Pools of the providers' colors: glass needs something to bend.
struct Glow: View {
  private let warm = Color(red: 0.85, green: 0.47, blue: 0.34)
  private let cool = Color(red: 0.26, green: 0.52, blue: 0.96)

  var body: some View {
    ZStack {
      RadialGradient(colors: [warm.opacity(0.5), .clear], center: .topLeading, startRadius: 0, endRadius: 320)
      RadialGradient(colors: [cool.opacity(0.5), .clear], center: .trailing, startRadius: 0, endRadius: 340)
    }
  }
}

/// Apple's Liquid Glass from macOS 26 on; before that, frosted glass with a lit rim.
struct GlassPane: ViewModifier {
  @Environment(\.colorScheme) private var colorScheme
  private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

  @ViewBuilder func body(content: Content) -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      // Regular glass turns almost black in dark mode.
      content.glassEffect(colorScheme == .dark ? .clear : .regular, in: shape)
    } else {
      frosted(content)
    }
    #else
    frosted(content)
    #endif
  }

  private func frosted(_ content: Content) -> some View {
    content.background(.ultraThinMaterial, in: shape).overlay(
      shape.strokeBorder(
        LinearGradient(
          colors: [.white.opacity(0.6), .white.opacity(0.12), .white.opacity(0.12), .white.opacity(0.6)],
          startPoint: .topLeading, endPoint: .bottomTrailing)))
  }
}

extension View {
  @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      if prominent { buttonStyle(.glassProminent).controlSize(.large) } else { buttonStyle(.glass).controlSize(.large) }
    } else {
      plainButton(prominent: prominent)
    }
    #else
    plainButton(prominent: prominent)
    #endif
  }

  @ViewBuilder private func plainButton(prominent: Bool) -> some View {
    if prominent {
      buttonStyle(.borderedProminent).controlSize(.large)
    } else {
      buttonStyle(.bordered).controlSize(.large)
    }
  }
}

struct ContentView: View {
  // Not Documents: macOS would ask for permission each time the background updater runs.
  @AppStorage("folder") private var folder = NSHomeDirectory() + "/Library/Application Support/" + appName
  @State private var version: String?
  @State private var autoUpdate = true
  @State private var busy = false
  @State private var done = false
  @State private var failed = false
  @State private var message = "Downloads about 11 MB and uses about 34 MB of disk space."

  private var installed: Bool { FileManager.default.fileExists(atPath: folder + "/installed.txt") }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(appName).font(.title2.bold())
          Text(version.map { "Your usage and limits in the sidebar of T3 Code \($0)." } ?? "T3 Code was not found in the Applications folder.")
            .foregroundStyle(.secondary)
        }
      }
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Install in").foregroundStyle(.secondary)
          HStack {
            Text((folder as NSString).abbreviatingWithTildeInPath)
              .lineLimit(1).truncationMode(.middle).help(folder)
              .frame(maxWidth: .infinity, alignment: .leading)
            Button("Change…", action: chooseFolder).glassButton()
          }
        }
        Toggle("Update automatically when T3 Code is updated", isOn: $autoUpdate).toggleStyle(.switch)
        Text(message)
          .foregroundStyle(failed ? Color.red : Color.primary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(minHeight: 50, alignment: .topLeading)
        HStack {
          if installed && !done { Button("Uninstall", action: uninstall).glassButton() }
          Spacer()
          if busy { ProgressView().controlSize(.small) }
          if done {
            Button("Copy Path", action: copyPath).glassButton(prominent: true)
          } else {
            Button("Install", action: install).glassButton(prominent: true)
              .keyboardShortcut(.defaultAction).disabled(version == nil)
          }
        }
      }
      .padding(20)
      .modifier(GlassPane())
    }
    .disabled(busy)
    .padding(.horizontal, 24)
    .padding(.top, 8)
    .padding(.bottom, 24)
    .frame(width: 540)
    .background { ZStack { Backdrop(); Glow() }.ignoresSafeArea() }
    .task {
      let result = await runScript(["version"])
      version = result.status == 0 ? result.output : nil
    }
  }

  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Choose"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    folder = url.lastPathComponent == appName ? url.path : url.appendingPathComponent(appName).path
  }

  private func copyPath() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(folder + "/frontend", forType: .string)
  }

  private func install() {
    run(["install", folder] + (autoUpdate ? ["--auto-update"] : []), busyText: "Downloading and installing…") {
      done = true
      copyPath()
      message = "Done! One more step, in T3 Code: choose View › Use Custom Frontend…, paste the copied path and choose Trust and Use."
    }
  }

  private func uninstall() {
    let alert = NSAlert()
    alert.messageText = "Uninstall the widget?"
    alert.informativeText = "First, in T3 Code, choose View › Restore Bundled Frontend."
    alert.addButton(withTitle: "Uninstall")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    run(["uninstall", folder], busyText: "Uninstalling…") { message = "The widget was uninstalled." }
  }

  private func run(_ arguments: [String], busyText: String, success: @escaping () -> Void) {
    busy = true
    failed = false
    message = busyText
    Task {
      let result = await runScript(arguments)
      busy = false
      failed = result.status != 0
      if failed {
        message = result.output.split(separator: "\n").last.map(String.init) ?? "Something went wrong."
      } else {
        success()
      }
    }
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct WidgetApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  var body: some Scene {
    WindowGroup(appName) { ContentView() }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize)
  }
}
