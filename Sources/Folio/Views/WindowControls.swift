import SwiftUI

@MainActor final class ViewerAppDelegate: NSObject, NSApplicationDelegate {
    static weak var workspace: Workspace?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Self.workspace?.prepareToClose() == false ? .terminateCancel : .terminateNow
    }
    func applicationWillResignActive(_ notification: Notification) { Self.workspace?.checkpoint() }
}

struct WindowBridge: NSViewRepresentable {
    let workspace: Workspace
    func makeCoordinator() -> Guard { Guard(workspace: workspace) }
    func makeNSView(context: Context) -> NSView {
        let view = AttachmentView()
        view.attach = { [weak guarder = context.coordinator] window in
            guard let guarder, let window, window.delegate !== guarder else { return }
            guarder.original = window.delegate; window.delegate = guarder
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
    final class AttachmentView: NSView {
        var attach: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attach?(window) }
    }
    final class Guard: NSObject, NSWindowDelegate {
        let workspace: Workspace
        weak var original: NSWindowDelegate?
        init(workspace: Workspace) { self.workspace = workspace }
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            workspace.prepareToClose() && (original?.windowShouldClose?(sender) ?? true)
        }
        func windowDidResignKey(_ notification: Notification) {
            workspace.checkpoint(); original?.windowDidResignKey?(notification)
        }
        override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || original?.responds(to: selector) == true }
        override func forwardingTarget(for selector: Selector!) -> Any? { original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector) }
    }
}
