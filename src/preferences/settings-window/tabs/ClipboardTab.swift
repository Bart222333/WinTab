import Cocoa

/// Settings section for BenTab's built-in Clipboard History (text + screenshots).
class ClipboardTab {
    private static var masterToggle: Switch?
    private static var shortcutDropdown: NSPopUpButton?
    private static var maxItemsDropdown: NSPopUpButton?
    private static var saveImagesToggle: Switch?
    private static var countLabel: LightLabel?
    private static var openButton: NSButton?
    private static var clearButton: NSButton?
    private static var historyObserver: NSObjectProtocol?

    static func initTab() -> NSView {
        cleanup()

        let enableSwitch = LabelAndControl.makeSwitch("clipboardEnabled") { _ in
            refreshStates()
        }
        masterToggle = enableSwitch

        let shortcutMenu = LabelAndControl.makeDropdown("clipboardShortcut", ClipboardShortcutPreference.allCases)
        shortcutDropdown = shortcutMenu

        let maxItemsMenu = LabelAndControl.makeDropdown("clipboardMaxItems", ClipboardMaxItemsPreference.allCases)
        maxItemsDropdown = maxItemsMenu

        let saveImagesSwitch = LabelAndControl.makeSwitch("clipboardSaveImages")
        saveImagesToggle = saveImagesSwitch

        let openBtn = NSButton(
            title: NSLocalizedString("Open Clipboard…", comment: "Clipboard settings"),
            target: self,
            action: #selector(openClipboardClicked)
        )
        openBtn.bezelStyle = .rounded
        openButton = openBtn

        let clearBtn = NSButton(
            title: NSLocalizedString("Clear History", comment: "Clipboard settings"),
            target: self,
            action: #selector(clearHistoryClicked)
        )
        clearBtn.bezelStyle = .rounded
        clearButton = clearBtn

        let countText = TableGroupView.makeText("", bold: false)
        countText.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        countText.textColor = .secondaryLabelColor
        countLabel = countText

        let table = TableGroupView(width: SettingsWindow.contentWidth)
        table.addRow(TableGroupView.Row(
            leftTitle: NSLocalizedString("Enable clipboard history", comment: "Clipboard settings"),
            subTitle: NSLocalizedString("Record copied text and screenshots in the background. Password manager entries are automatically ignored.", comment: "Clipboard settings"),
            rightViews: [enableSwitch]
        ))
        table.addRow(TableGroupView.Row(
            leftTitle: NSLocalizedString("Open clipboard shortcut", comment: "Clipboard settings"),
            rightViews: [shortcutMenu]
        ))
        table.addRow(TableGroupView.Row(
            leftTitle: NSLocalizedString("Maximum history items", comment: "Clipboard settings"),
            rightViews: [maxItemsMenu]
        ))
        table.addRow(TableGroupView.Row(
            leftTitle: NSLocalizedString("Save screenshots & images", comment: "Clipboard settings"),
            subTitle: NSLocalizedString("Stores PNG thumbnails locally up to 80 MB with automatic cleanup.", comment: "Clipboard settings"),
            rightViews: [saveImagesSwitch]
        ))
        table.addRow(TableGroupView.Row(
            leftTitle: NSLocalizedString("Stored history", comment: "Clipboard settings"),
            rightViews: [countText, openBtn, clearBtn]
        ))

        historyObserver = NotificationCenter.default.addObserver(
            forName: .benTabClipboardHistoryDidChange,
            object: nil,
            queue: .main
        ) { _ in
            refreshStates()
        }

        refreshStates()
        return table
    }

    static func cleanup() {
        if let observer = historyObserver {
            NotificationCenter.default.removeObserver(observer)
            historyObserver = nil
        }
        masterToggle = nil
        shortcutDropdown = nil
        maxItemsDropdown = nil
        saveImagesToggle = nil
        countLabel = nil
        openButton = nil
        clearButton = nil
    }

    private static func refreshStates() {
        let enabled = Preferences.clipboardEnabled
        shortcutDropdown?.isEnabled = enabled
        maxItemsDropdown?.isEnabled = enabled
        saveImagesToggle?.isEnabled = enabled
        openButton?.isEnabled = enabled

        let count = ClipboardManager.shared.historyCount
        let fmt = NSLocalizedString("%d items", comment: "Clipboard count pill")
        countLabel?.stringValue = String(format: fmt, count)
        clearButton?.isEnabled = count > 0
    }

    @objc private static func openClipboardClicked() {
        ClipboardManager.showPanel()
    }

    @objc private static func clearHistoryClicked() {
        ClipboardManager.clearHistory()
    }
}
