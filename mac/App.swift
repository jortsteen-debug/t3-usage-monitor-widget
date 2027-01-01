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

struct ContentView: View {
  // Not Documents: macOS would ask for permission each time the background updater runs.
  @AppStorage("folder") private var folder = NSHomeDirectory() + "/Library/Application Support/" + appName
  @State private var version: String?
  @State private var autoUpdate = true
  @State private var busy = false
  @State private var done = false
  @State private var failed = false
  @State private var message = "Downloadt ongeveer 11 MB en gebruikt ongeveer 34 MB schijfruimte."

  private var installed: Bool { FileManager.default.fileExists(atPath: folder + "/installed.txt") }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(appName).font(.title2.bold())
        Text(version.map { "Je verbruik en limieten in de zijbalk van T3 Code \($0)." } ?? "T3 Code is niet gevonden in de map Apps.")
          .foregroundStyle(.secondary)
      }
      HStack {
        Text((folder as NSString).abbreviatingWithTildeInPath)
          .lineLimit(1).truncationMode(.middle)
          .frame(maxWidth: .infinity, alignment: .leading)
        Button("Wijzigen…", action: chooseFolder)
      }
      Toggle("Automatisch bijwerken als T3 Code wordt bijgewerkt", isOn: $autoUpdate)
      Text(message)
        .foregroundStyle(failed ? Color.red : Color.primary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 50, alignment: .topLeading)
      HStack {
        if installed && !done { Button("Verwijderen", action: uninstall) }
        Spacer()
        if busy { ProgressView().controlSize(.small) }
        if done {
          Button("Pad kopiëren", action: copyPath)
        } else {
          Button("Installeren", action: install).keyboardShortcut(.defaultAction).disabled(version == nil)
        }
      }
    }
    .disabled(busy)
    .padding(24)
    .frame(width: 500)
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
    panel.prompt = "Kies"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    folder = url.lastPathComponent == appName ? url.path : url.appendingPathComponent(appName).path
  }

  private func copyPath() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(folder + "/frontend", forType: .string)
  }

  private func install() {
    run(["install", folder] + (autoUpdate ? ["--auto-update"] : []), busyText: "Downloaden en installeren…") {
      done = true
      copyPath()
      message = "Klaar! Nog één stap, in T3 Code: kies View › Use Custom Frontend…, plak het gekopieerde pad en kies Trust and Use."
    }
  }

  private func uninstall() {
    let alert = NSAlert()
    alert.messageText = "Widget verwijderen?"
    alert.informativeText = "Kies eerst in T3 Code: View › Restore Bundled Frontend."
    alert.addButton(withTitle: "Verwijderen")
    alert.addButton(withTitle: "Annuleren")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    run(["uninstall", folder], busyText: "Verwijderen…") { message = "De widget is verwijderd." }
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
        message = result.output.split(separator: "\n").last.map(String.init) ?? "Er ging iets mis."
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
    WindowGroup(appName) { ContentView() }.windowResizability(.contentSize)
  }
}
