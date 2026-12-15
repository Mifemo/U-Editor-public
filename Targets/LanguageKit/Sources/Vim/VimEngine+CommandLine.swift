import Foundation

/// The command line (`:`, `/`, `?`): typing, history and starting a search.
extension VimEngine {
    func beginCommandLine(prompt: Character, prefill: String) {
        returnMode = mode
        mode = .commandLine
        commandPrompt = prompt
        commandLineText = prefill
        historyIndex = nil
    }

    func beginSearchInput(forward: Bool, pending: VimCommand?) {
        searchContext = pending
        beginCommandLine(prompt: forward ? "/" : "?", prefill: "")
    }

    func processCommandLine(_ key: String) {
        switch key {
        case "<Esc>", "<C-c>":
            cancelCommandLine()
        case "<CR>", "<C-j>":
            executeCommandLine()
        case "<BS>", "<C-h>":
            if commandLineText.isEmpty { cancelCommandLine() } else { commandLineText.removeLast() }
        case "<C-u>":
            commandLineText = ""
        case "<C-w>":
            var text = commandLineText
            while let last = text.last, VimChars.isBlank(last) { text.removeLast() }
            while let last = text.last, !VimChars.isBlank(last) { text.removeLast() }
            commandLineText = text
        case "<Up>", "<Down>":
            browseHistory(older: key == "<Up>")
        case "<Tab>":
            commandLineText += "\t"
        default:
            if key.count == 1 {
                commandLineText += key
            } else {
                out.handled = false
            }
        }
    }

    private func browseHistory(older: Bool) {
        let history = commandPrompt == ":" ? exHistory : searchHistory
        guard !history.isEmpty else { return }
        var index = historyIndex ?? history.count
        index += older ? -1 : 1
        if index < 0 { index = 0 }
        if index >= history.count {
            historyIndex = nil
            commandLineText = ""
            return
        }
        historyIndex = index
        commandLineText = history[index]
    }

    func cancelCommandLine() {
        mode = returnMode
        searchContext = nil
        commandLineText = ""
        historyIndex = nil
    }

    private func executeCommandLine() {
        let text = commandLineText
        let prompt = commandPrompt
        mode = returnMode
        commandLineText = ""
        historyIndex = nil
        if prompt == ":" {
            if !text.isEmpty { exHistory.append(text) }
            executeEx(text)
        } else {
            performSearch(text, forward: prompt == "/")
        }
    }

    private func performSearch(_ pattern: String, forward: Bool) {
        if !pattern.isEmpty { searchHistory.append(pattern) }
        let pending = searchContext
        searchContext = nil
        let motion = VimMotion(forward ? "/" : "?", text: pattern)
        if let command = pending,
           case .op(let op, let target, let count2, let surround) = command.kind,
           case .motion(var typed) = target {
            typed.text = pattern
            var resumed = command
            resumed.keys += pattern.map { String($0) } + ["<CR>"]
            resumed.kind = .op(op, .motion(typed), count2: count2, surround: surround)
            runOperator(resumed, op: op, target: .motion(typed), count2: count2, surround: surround)
            return
        }
        guard let result = evalMotion(motion, count: nil, from: cursor, operatorPending: false) else { return }
        applyMotionResult(result)
    }
}
