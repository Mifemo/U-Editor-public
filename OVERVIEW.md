# U-Editor Overview

## Purpose

U-Editor is organized as a modular editing platform that separates core editor logic, UI concerns, integrations, and tooling into distinct Swift package boundaries.

## High-Level Architecture

### 1) Entry Targets

- **U-Editor-App (`Targets/U-EditorCore`)**
  - Primary app/core executable target
  - Composes local packages and application-level orchestration

- **U-Editor-CLI (`Targets/U-Editor-CLI`)**
  - Command-line workflows
  - Includes project scaffolding and automation helpers

### 2) Package Layer (`Packages/`)

- **TextEngine**: text model and editing logic
- **DocumentFormats**: format parsing/serialization capabilities
- **UIComponents**: shared UI building blocks
- **GitIntegration**: git-related operations
- **LSPClient**: language server protocol integration
- **TerminalUI**: terminal-driven UI/helpers
- **AIProviders**: AI provider abstraction/integration points
- **Testing**: shared testing utilities
- **ArchitectureSupport**: cross-cutting architectural helpers

## Build & Platform Strategy

- Swift Package Manager is the primary build system.
- Package manifests and generated scaffold templates target:
  - **macOS 26+** (the app; Liquid Glass design)
  - **iOS 15+**
- Xcode project deployment target is aligned to **macOS 26.0**.

## Why This Structure

- Clear boundaries reduce coupling across editor subsystems.
- Reusable packages support gradual evolution and safer refactoring.
- CLI and app targets can evolve independently while sharing core modules.

## Development Flow

1. Implement or update features within the relevant package.
2. Compose behavior in app/core or CLI targets.
3. Validate with `swift build` and `swift test`.
4. Update docs when behavior or platform expectations change.

## Build Status & Recent Work

**Current Status**: ✅ Clean build with zero compilation errors

The project was recently debugged from 1,573 compilation errors to a fully functional clean build. Key fixes applied:

### Swift 6 Compatibility
- ChatReducer @Reducer macro now includes required `typealias State` and `typealias Action` declarations
- @ObservableState correctly applied only to State structs, not Action enums
- Proper async/await patterns in SwiftUI views

### Platform Support
- iOS-specific code properly guarded with `#if os(iOS)` conditionals
- Platform-specific SwiftUI modifiers now compile correctly on all targets

### Type System
- SystemPrompt implements custom Codable for non-Codable optional fields
- ContextBuilder tuple unpacking corrected
- Enum case names (ConflictResolutionSide) synchronized across all callsites

### Documentation
For comprehensive details about the debugging work and all fixes applied, see:
- [`BUILD_DEBUG_COMPLETE.md`](./docs/history/BUILD_DEBUG_COMPLETE.md) - Complete technical documentation
- [`AI_WORK_TRANSCRIPT.md`](./docs/history/AI_WORK_TRANSCRIPT.md) - Full work transcript
- [`COMPLETION_SUMMARY.md`](./docs/history/COMPLETION_SUMMARY.md) - Summary overview

### Build Requirements
- **Xcode**: 26+ (macOS 26 SDK, Swift 6.2 toolchain; the package keeps the Swift 5 language mode)
- **macOS**: 26+ to build and run the app
- Environment: Git config vars must be unset before building (see README.md for details)
