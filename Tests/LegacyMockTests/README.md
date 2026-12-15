# Legacy mock-based tests (not built)

These files are **not part of any SwiftPM target** and are never compiled or run. They exercise mock types defined
inside the same files (for example their own OAuth URL builder or compiler error parser) and not the real code of
`U-EditorCore`, so they would pass without proving anything.

The real unit tests live in `Tests/AppTests` (app logic), `Tests/CLIUnitTests` (CLI services),
`Tests/TextEngineTests` and `Packages/*/Tests`. Port anything still useful from here to those targets and delete
this folder.
