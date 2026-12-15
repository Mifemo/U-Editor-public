# U-Editor: Architecture, Code Walkthrough and Review

Scope: a read of the whole repository plus the review passes listed below. The early passes were done without a
Swift toolchain; since then every change is built and tested by the macOS CI workflow (`.github/workflows/build.yml`:
`swift build`, CLI smoke test, `swift test`), so the code described here compiles and its tests pass.

## 1. Big picture

```
            +-------------------------- Package.swift --------------------------+
            |  U-Editor-App (Targets/U-EditorCore)     U-Editor-CLI              |
            |  SwiftUI + TCA, ~38k lines               ArgumentParser, ~3k lines |
            +--------------+---------------------------------+------------------+
                           | depends on                      | depends on
                 MarkdownCore, TextEngine, UIComponents, ...   TextEngine
```

**Important reality check:** nearly all functionality lives *inside the two executable targets*. Six of nine local
packages contain only an empty placeholder struct (`public struct X { public init() {} }`); `ArchitectureSupport`
(OS-version helpers), `UIComponents` (theme, split view, platform adapters) and, since this pass, `TextEngine`
(text buffer, syntax highlighter, find/replace, `.editorconfig`) have real code. The app and CLI do not use
`TextEngine` yet. The modular structure described in OVERVIEW.md is therefore still partly aspirational.

## 2. GUI app (`Targets/U-EditorCore`)

### State management
`App/AppState.swift` defines `AppState` (workspace, tabs, layout, theme, preferences, output, git, chat, right panel)
and `AppReducer`, which dispatches each `Action` to a handler that mutates one slice and returns an `Effect`.
Views read a TCA `Store`. `GitReducer` and `ChatReducer` are feature reducers with real effects (network, git).

### Subsystems

| Folder | Responsibility | Key types |
|---|---|---|
| `AI/` | Provider protocol (`AIProvider`, `ChatRequest`, `AIProviderError`), five providers, `AIProviderFactory` (cache + Keychain lookup), `ChatReducer`, streaming handler, inline completion + ghost text, prompts, context builder | `AIProviderFactory`, `CredentialManager`, `KeychainWrapper` |
| `Git/` | `ProcessGitBackend` runs `/usr/bin/git`; `GitService` facade; `DiffParser`, `Conflict3WayParser`; `GitHubClient`/`GitLabClient` for PR/MR; `AuthenticationManager`; views | `GitServiceProtocol`, `GitState`, `GitReducer` |
| `LSP/` | JSON-RPC `LSPClient`, `LSPServerManager`, `LanguageRegistry` (server discovery), `DiagnosticsManager`, `NavigationService`, `LSPEditorBridge` (editor integration), DAP client/controller | `LSPEditorBridge`, `DebuggerController` |
| `Terminal/` | `PTYManager`/`PTYSession`, `ProcessRunner`, `ANSIParser`, `CompilerErrorParser`, build console reducer and views | `ProcessRunner` |
| `Preview/` | `MarkdownRenderer` (custom), WebView bridge, `PrintingEngine` | `PreviewModel` |
| `FileSystem/` | Sandbox bookmarks (`FileSecurityManager`), `FileSystemManager`, `FileSystemWatcher` | |
| `Views/` | `MacOSEditorView` (NSTextView wrapper, 1.6k lines), syntax highlighting, tab bar, quick open, file tree | |
| `Project/ Tabs/ Layout/ Theming/ Preferences/` | Value-type models/state | |

### Data flow example (AI chat)
UI action -> `ChatReducer` -> `AIProviderFactory.provider(for:)` (Keychain key via `CredentialManager`) ->
provider streams via `StreamingResponseHandler` -> state updates -> `MessageBubbleView`.

## 3. CLI (`Targets/U-Editor-CLI`)

`main.swift` defines `UEditorCLI` with subcommands `build`, `format`, `scaffold`, `export` (default), `parse`.
Commands are thin: they parse arguments, call a service (`BuildService`, `FormatterService`, `ScaffoldService`,
`DocumentService`, `BatchOperationsService`), and print results. Errors are `CLIError` with description,
reason, recovery suggestion and exit code (2 usage / 1 other). `TemplateManager` loads custom scaffold templates
from `~/.u-editor/templates`.

## 4. Packages

| Package | Status |
|---|---|
| ArchitectureSupport | Real: `OSVersion`, `#available` helpers |
| TextEngine | `TextBuffer` (gap buffer, undo/redo), `SyntaxHighlighter` (16 languages), find/replace, `.editorconfig` reader, plus forward-looking availability patterns |
| UIComponents | Real: `Theme`, `ThemePersistence`, split view, iOS/macOS adapters |
| AIProviders, DocumentFormats, GitIntegration, LSPClient, TerminalUI, Testing | Empty placeholders |

<a id="review"></a>
## 5. Code review and what was fixed

Legend: **Fixed** = changed in this pass (unverified by a compiler, see top); **Open** = still to do.

### Fixed: correctness and robustness

| # | Area | Problem | Fix |
|---|---|---|---|
| 1 | `ProcessCapture`, `GitProcessBackend`, `BuildService` | Waiting for exit before draining pipes (or reading stdout before stderr) deadlocks on output > 64 KiB | Both pipes are drained concurrently (`ProcessCapture.run`) |
| 2 | `GitProcessBackend` | Output was fully trimmed, destroying the leading space of ` M file` and corrupting the first status line | Only trailing newlines are removed |
| 3 | `GitProcessBackend` | `isRepository` only looked for `.git` in the folder | Uses `rev-parse --is-inside-work-tree` |
| 4 | `GitProcessBackend` | Branch/ref/path/URL arguments could be parsed as options (`--upload-pack=...`); manual conflict resolution could write outside the repo; `getCommitHistory(page: 0)` produced `--skip -10` (git panel showed no commits); `push --force` | `validatedRef`, `--` separators, path containment check, clamped paging, `--force-with-lease`, non-interactive environment (`GIT_TERMINAL_PROMPT=0`, `GIT_EDITOR=true`) |
| 5 | `GeminiAIProvider` | API key in URL; streaming never produced text (no `alt=sse`, lines not decoded) | Key in `x-goog-api-key`; SSE parsing; cancellable stream |
| 6 | `ClaudeAIProvider` | `x-api-key: Bearer <key>` (always 401), invalid `anthropic-version`, `null` stop reason and `message_delta` events aborted the stream, system messages dropped | Raw key, `2023-06-01`, tolerant decoding, system messages folded into `system`, `stop_sequences`, `Retry-After` |
| 7 | `OpenAIAIProvider` | Stream ended with a decode error (`data: [DONE]` never recognized) | Terminator handled; `stop` sequences; `Retry-After` |
| 8 | `OllamaAIProvider` | Final `done` marker swallowed; 30 s timeout too short for model loading | Forwarded; 120 s |
| 9 | `AsyncURLSessionStreamingAdapter` | Request body on a GET request (ignored) | POST when a body is set |
| 10 | `ChatReducer` | The attached editor context was never sent to the model (only a sentence claiming it was); a second message appended to the first one's partial answer | Context text added to the system prompt; streaming message reset |
| 11 | `LSPClient` | `0`/`1` numbers were encoded as `false`/`true` (NSNumber bridging), `shutdown` always failed and never stopped the server, requests could hang forever, server-initiated requests were never answered | `JSONDecoder` based conversion, correct shutdown order, 30 s timeout, pending requests failed on exit, empty replies to server requests |
| 12 | `DebuggerController` | Reads `threadID` but DAP sends `threadId`: debugger never reached the paused state | Fixed key |
| 13 | `ServerConfig` | `isExecutable` accepted any file; config path typo (`~/.ureditor`) | Checks the executable bit; reads `~/.u-editor/languageServers.json` first |
| 14 | `DiffParser` | Removed lines starting with `-- ` or added lines starting with `++` were taken for file headers/dropped; a single counter was used as both old and new line number (wrong gutter markers); paths with spaces; renames | Header detection only before the first hunk; independent old/new numbering from hunk headers; rename support |
| 15 | `Conflict3WayParser` | Empty sides were dropped; `|||||||` without trailing space missed; `hasConflicts` matched any `=======` (e.g. Markdown) | Fixed |
| 16 | `ANSIParser` | Duplicate `case 38/48` made RGB colors unreachable and leaked garbage codes; `UInt8(...)` could trap; `ESC[m` ignored; unknown CSI sequences swallowed text until the next `m/H/J/K`; styles never switched off | Rewritten SGR handling, any CSI final byte ends a sequence |
| 17 | `CompilerErrorParser` | Colored compiler output (PTY) never matched; `10:20:30: x` timestamps matched as locations; no modern Rust location support | Strips ANSI, requires a file extension, parses `--> file:line:col` |
| 18 | `ProcessRunner` | `waitpid(-1)` on SIGCHLD stole exit statuses of *other* child processes (git, LSP); multi-byte characters split across reads were dropped | `terminationHandler`, `UTF8StreamDecoder` |
| 19 | `PTYSession` | Same UTF-8 loss; output right before exit lost; large pastes silently truncated | Decoder, drain until EOF, retrying writes |
| 20 | OAuth (`AuthenticationManager`) | Authorize URLs pointed at `github.com/authorize`; `state` contained `+` (read back as space); GitLab form body not encoded | Fixed paths, base64url state, `URLComponents` |
| 21 | `GitHubClient` | Every failure was `invalidResponse` | 401 -> `invalidToken`, rate limit -> `rateLimited` |
| 22 | Markdown preview | `#anchor` link clicks interpolated document text into JavaScript (script injection) | Value passed as JSON string literal |
| 23 | `MacOSEditorView` | Switching tabs/files silently discarded unsaved edits; opening a file overwrote the project root (file tree clicks then resolved wrong paths); "Replace" replaced all matches; export wrote to a hidden temp file; `formatDocument` converted tabs in Makefiles/Go | Confirmation dialog, project root kept, first match only, save panel, safer formatting |
| 24 | `RootWindowView` | `Open Folder` and `Search Symbols` both used shift-command-O | Open Folder is now option-command-O |
| 25 | `FileSecurityManager` | Unbalanced start/stop access; corrupt defaults wiped bookmarks | Reference counting; corrupt data kept under `<key>.corrupt` |
| 26 | CLI `FormatterService` | **Destroyed code**: `(indent / 4) * size` flattened 2-space YAML/JS/Python to column 0; Markdown lost all leading whitespace; JSON `/` escaped | Conservative whitespace formatter (see type docs) |
| 27 | CLI `DocumentService` | No escaping (HTML/LaTeX/RTF injection), no inline Markdown, bare `<li>`, no size limit, non-UTF-8 crash | Escaping, `<ul>`, inline formatting, 100 MB limit, clear errors |
| 28 | CLI global options | `--verbose/--quiet/--format/--enable-batch` were parsed and ignored | Published via `CLIRuntime`; `--format json` for `build` and `parse` |
| 29 | CLI batch | Per-file work was actor-isolated (batch ran sequentially); `u-editor format a b` formatted only `a`; output extension `.latex` | `nonisolated`, auto batch, extension mapping, no self-overwrite |
| 30 | CLI `build` | Forwarded its own flags to the built program; `.package` target names cut wrongly | Fixed |
| 31 | `ScaffoldService` | Project name allowed path traversal | Name validation |
| 32 | Repo | Tracked `xcuserdata`, `.swiftpm`, `src/*.ts` stubs, 10 status files and a terminal log in the root, tests importing a module that has no such types | Untracked/moved to `docs/history/`, `TextBuffer` etc. implemented |

### Added (first pass)

- **TextEngine**: `GapBuffer`, `TextBuffer` (undo/redo, line/column mapping), `SyntaxHighlighter` (Swift, Python, JS/TS,
  JSON, Markdown, YAML, HTML, CSS, C/C++, Java, Go, Rust, Ruby, shell), `findAll`/`replaceAll`, `.editorconfig` reader.
- **Session restore** (`SessionStore`), `UTF8StreamDecoder`, `ProcessCapture`, CLI JSON output.

### Second pass: wiring and the open items

| Item | Result |
|---|---|
| TextEngine in the editor | The find bar uses `TextBuffer.findAll/replaceAll`: case, whole word and regex toggles, real "Find Next" (selects the match and wraps), "Replace" (next match) and "Replace All" (one step, `$1` in regex mode). New notification `ueSelectRange`. |
| `.editorconfig` | Used by the editor's Format action (`indent_style`, `indent_size`, `tab_width`, trimming, final newline, `end_of_line`) and by the CLI `format` command / batch mode (`FormatterService.configured(forFile:)`: indent width and line endings). |
| Tests | New SwiftPM test targets `U-EditorAppTests` (diff, conflict, ANSI, compiler-error parsers, UTF-8 decoder, JSON-RPC ids, session store, and the real `git` binary in a temporary repository: porcelain status, 2 MB diff, option injection, `.both` resolution) and `U-EditorCLIUnitTests` (formatter, converters, scaffold validation). The six mock-based files moved to `Tests/LegacyMockTests/` (not built, with a README). The assertion-less `MultiWindowSupportTests` class was removed. |
| Debugger | `DAPClient` now speaks the real protocol: `Content-Length` framing (it used to write newline-delimited JSON), responses matched by `request_seq` (it used the adapter's own `seq`), `success: false` becomes an error, reads run off the actor (the old read loop blocked it), timeouts, replies to reverse requests. `launch` follows the spec order (launch, wait for `initialized`, `configurationDone`, launch response). The registry lists only real DAP servers (`lldb-dap`, `debugpy`, `delve`), is mutable (`registerDebugger` works) and deterministic; discovery searches `PATH`, common folders and `xcrun -f lldb-dap`. |
| JSON-RPC ids | `JSONRPCID` (int or string): replies to server requests echo the id exactly. |
| State persistence | `AppStatePersistence` stores layout, theme and preferences in `~/Library/Application Support/U-Editor/state.json` (git/chat/output state is deliberately not stored: it contains credentials). |
| Git hosts | `GitLabClient` maps 401/429; `GitHubClient.listIssueComments` pairs with `addComment`; `ConflictResolutionSide.both` is implemented (ours then theirs, markers removed). |
| Smaller fixes | `ServerConfig` expands `*` in search paths (`glob`); the Markdown preview only reloads when the HTML changed; `ProviderSystemPrompts` picks a language prompt and a provider hint (the chat passes the language of the attached file); `UIComponents.Theme` renamed `ColorSchemePreference` and no longer shares the `UEditorTheme` defaults key with the editor theme; the `Testing` package module is now `UEditorTesting`; empty placeholder packages are no longer linked by the root manifest. |
| God objects | `MacOSEditorView` lost its toolbar, tab bar, run plan and menu target (`MacOSEditorChrome.swift`, `RunPlan.swift`, `CodeActionMenuTarget.swift`); `LSPEditorBridge` lost its wire types (`LSPWireTypes.swift`); `SystemPrompts` lost its model types (`SystemPromptModels.swift`). The editor view is still about 1,640 lines. |
| New features | Auto-save (Settings > General, 2 s after the last edit, only for saved files), Go to Line (Cmd-L), dirty tracking against the saved text (loading a file used to mark it modified because the change handler fired after `isSaved = true`), provider specific prompts, `.editorconfig`. |
| Other bugs found on the way | The CLI language guard rejected python, javascript, typescript and rust (it compared language names with the extension table). `DebuggerController.discoverDebugger` never found `python`. |

### Third pass

| Item | Result |
|---|---|
| Per-tab buffers | Unsaved text of a file is kept in `tabBuffers` when you switch tabs and comes back when you return (dirty marker stays). Only an untitled document or closing a modified tab asks. *Save All* now writes every stashed buffer too (it used to save only the active file). |
| Debugger UI | New **Debug** menu: toggle breakpoint (Cmd-\), start/stop (Option-Cmd-D), continue, step over/into/out. Breakpoints are kept per file and sent on start and on change; pause, stack frames and exit are reported in the console and the editor jumps to the paused line (`MacOSEditorView+Debug.swift`). Needs `lldb-dap`, `debugpy` or `dlv`. |
| LSP | Every language in `LanguageRegistry` is wired (it was Swift only); diagnostics are listened to per language (a second language used to get none). |
| Chat | A warning appears when the attached context exceeds 20,000 characters and will be cut. |
| Code size | `MacOSEditorView` is down to about 1,380 lines: find/replace, build/run and export/format moved to `MacOSEditorView+Find/+BuildRun/+Export.swift` (members widened from `private` to internal so extensions can use them). |

### Fourth pass

| Item | Result |
|---|---|
| Automatic chat context | `DefaultContextBuilder.buildContext` now picks the selection, else the open file (unsaved buffer, 8,000 characters), else the project tree. The editor passes an `EditorContextSnapshot` to `ChatUIView(editorState:)`; a checkbox "Include editor context" turns it off, and the header shows what is attached. The selection is tracked through the new `onSelectionChange` of the editor view. `ChatUIView` also now sends the provider/language system prompt and the context (before, the context was shown but never sent). |
| Chat streaming bug | The first streamed chunk overwrote the user's own message. The answer is now appended once and updated in place. |
| Editor view split | `MacOSEditorView.swift` shrank from about 1,380 to about 800 lines: `+Files`, `+Tabs`, `+Notifications`, `+Session`, `+Find`, `+BuildRun`, `+Export`, `+Debug`. |
| Chat on `ChatReducer` | `ChatUIView` no longer keeps its own messages: it renders `ChatState` from a `StoreOf<ChatReducer>` (created once in the editor view) and sends actions. That gives it the reducer's context-aware system prompt, cancellable streaming (new `.cancelStreaming` action and a stop button that keeps the partial answer), error banner with dismiss, and persistence of the history and provider (restored on appear). Both original bugs (context not sent, user message overwritten by the first chunk) are gone because the view no longer builds requests or streams itself. `AIRightPanelView` and `AISheetView` (unused) get their own store. |
| Tests | `ContextBuilderTests` (selection wins, file excerpt cap, project tree, none). |

### Still open

1. The placeholder packages (`AIProviders`, `DocumentFormats`, `GitIntegration`, `LSPClient`, `TerminalUI`,
   `Testing`) are still in the repository but linked by no target (see `Package.swift`); delete them unless someone
   plans to fill them.
2. `MacOSEditorView` is split by concern into extensions (all share its `@State`), but it is still one SwiftUI struct;
   a real separation would move the logic into observable models (`EditorDocumentModel`, `TabsModel`) that views bind to.
3. The split editor shows the same text twice through a shared string, not a shared `NSTextStorage`: each side keeps
   its own undo stack and selection.
4. Undo history belongs to the text view, so it does not survive switching to another file and back.
5. Very large files (several MB) are slower to type in: some per-keystroke work (gutter width, decorations) still
   covers the whole document.
6. Exports: RTF loses images; LaTeX export of embeds (`![[file]]`) and raw HTML is approximate.
7. Only `lldb-dap`, `debugpy` and `delve` are registered as debug adapters (use `registerDebugger` for others); there
   is no watch-expression panel.

## 6. Suggested next steps

1. Move the editor's document state (text, selection, undo, buffers) into a model shared by both sides of the split
   editor and kept per tab, which also fixes items 3 and 4 above.
2. Measure typing latency on large files and make the ruler and decorations work only on visible lines.
3. Multi-cursor editing and a settings file (`settings.json`) next to the Settings window.
