import SwiftUI
#if os(macOS)

/// Editor ▸ Show as Table: CSV, TSV and other delimited text as an editable grid (see `TableGridSheet`).
extension MacOSEditorView {
    func showAsTable() {
        guard hasOpenDocument, !isViewerDocument else { return }
        showTableGrid = true
    }
}
#endif
