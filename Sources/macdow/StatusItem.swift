import Cocoa

/// The menu bar icon and its menu.
final class StatusItem: NSObject {
    private var item: NSStatusItem?

    func setVisible(_ visible: Bool) {
        guard visible != (item != nil) else { return }
        guard visible else {
            item.map(NSStatusBar.system.removeStatusItem)
            item = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "macdow")
        let menu = NSMenu()
        menu.addItem(withTitle: L("Settings…"), action: #selector(AppDelegate.showSettings), keyEquivalent: ",")
        menu.addItem(withTitle: L("Permissions…"), action: #selector(AppDelegate.showPermissions), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit macdow"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        self.item = item
    }
}
