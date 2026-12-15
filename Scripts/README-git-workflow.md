# U-Editor Git Workflow Guide

This document outlines the git branching strategy, commit conventions, and development workflow for the U-Editor project.

## Table of Contents
- [Branching Strategy](#branching-strategy)
- [Commit Conventions](#commit-conventions)
- [Pull Request Workflow](#pull-request-workflow)
- [Conflict Resolution](#conflict-resolution)
- [Release Process](#release-process)
- [Best Practices](#best-practices)

## Branching Strategy

U-Editor uses a modified Git Flow branching strategy optimized for collaborative development.

### Main Branches

- **main** - Production-ready code
  - Always stable and deployable
  - Protected branch with required reviews
  - Tagged with version numbers (v0.1.0, v0.2.0, etc.)

- **develop** - Integration branch for features
  - Contains latest development changes
  - Staging area for next release
  - Code review required before merge

### Feature Branches

- **feature/<name>** - New feature development
  - Example: `feature/ui-polish`, `feature/lsp-integration`
  - Branch from: `develop`
  - Merge back to: `develop` (via pull request)
  - Delete after merge

- **bugfix/<name>** - Bug fixes for upcoming release
  - Example: `bugfix/theme-colors`, `bugfix/lsp-crash`
  - Branch from: `develop`
  - Merge back to: `develop` (via pull request)

- **hotfix/<name>** - Urgent production fixes
  - Example: `hotfix/security-patch`
  - Branch from: `main`
  - Merge to both: `main` and `develop`
  - Tagged immediately

## Commit Conventions

All commits must follow conventional commit format with additional requirements for U-Editor.

### Commit Message Format

```
<type>: <subject> (<issue-ref>)

<body>

<footer>
```

### Type Prefixes

- **feat** - New feature
- **fix** - Bug fix
- **refactor** - Code restructuring without feature change
- **docs** - Documentation updates
- **style** - Code formatting (no logic changes)
- **test** - Test additions or modifications
- **chore** - Build process, dependencies, tooling

### Subject Line

- Use imperative mood ("add", not "added" or "adds")
- Don't capitalize first letter
- No period at end
- Maximum 50 characters
- Include issue reference: `feat: add theme system (#42)`

### Body

- Wrap at 72 characters
- Explain **what** and **why**, not how
- Separate from subject with blank line
- Use bullet points for multiple changes

### Footer

**Required:** Include Copilot co-author trailer
```
Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>
```

Additional footers for references:
- `Closes #123` - Auto-closes issue
- `Refs #123` - References issue without closing
- `BREAKING CHANGE: description` - Breaking API changes

### Example Commit

```
feat: implement LSP diagnostics viewer (#52)

- Parse diagnostic messages from language server
- Display with color-coding by severity
- Show inline error messages in editor

This enables developers to see syntax errors and type issues
directly in the editor without switching to a terminal.

Closes #52
Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>
```

## Pull Request Workflow

### Creating a Pull Request

1. Push feature branch to remote
2. Open PR against target branch (usually `develop`)
3. Fill PR template with:
   - Description of changes
   - Related issue numbers
   - Testing performed
   - Screenshots/demos if applicable

### PR Title Format

```
[Type] Brief description (#issue-number)
```

Examples:
- `[Feature] Add UI theme system (#42)`
- `[Fix] LSP completion crash on Windows (#56)`
- `[Refactor] Extract git commands to utilities (#63)`

### Review Process

1. Minimum 2 approvals required
2. All CI checks must pass
3. Branch must be up-to-date with target
4. No requested changes remaining
5. Squash and merge or create merge commit

### Merge Strategy

- **Feature merges**: Create merge commit (`--no-ff`) to preserve branch history
- **Hotfix merges**: Create merge commit to both `main` and `develop`
- **Commit history**: Keep linear history with descriptive commits

## Conflict Resolution

### Preventing Conflicts

1. Keep branches short-lived (ideally < 1 week)
2. Regularly sync with target branch
3. Communicate about areas you're modifying

### Resolving Conflicts

When conflicts occur during merge:

```bash
# 1. Identify conflicted files
git status

# 2. Open each conflicted file and resolve manually
# Markers: <<<<<<< HEAD | ======= | >>>>>>> branch-name

# 3. Mark as resolved
git add <resolved-file>

# 4. Complete the merge
git commit -m "Resolve merge conflicts"
```

### Conflict Markers

```
<<<<<<< HEAD
  This is from the current branch (main/develop)
=======
  This is from the feature branch being merged
>>>>>>> feature/branch-name
```

### Best Practice Resolution

- Discuss complex conflicts with the original author
- Run tests after resolving to ensure logic is correct
- Use merge drivers for code-generated files if available

## Release Process

### Version Numbering

U-Editor uses Semantic Versioning: `MAJOR.MINOR.PATCH`

- **MAJOR** - Breaking changes (v1.0.0 → v2.0.0)
- **MINOR** - New features, backward compatible (v1.0.0 → v1.1.0)
- **PATCH** - Bug fixes, patches (v1.0.0 → v1.0.1)

### Release Workflow

1. **Prepare Release**
   ```bash
   git checkout develop
   git pull origin develop
   git checkout -b release/v0.2.0
   ```

2. **Update Version**
   - Update version in `package.json`, `Cargo.toml`, etc.
   - Update `CHANGELOG.md`
   - Commit: `chore: bump version to 0.2.0 (#100)`

3. **Create Release Tag**
   ```bash
   git tag -a v0.2.0 -m "Version 0.2.0 - Features and fixes"
   git push origin v0.2.0
   ```

4. **Merge to Main**
   ```bash
   git checkout main
   git pull origin main
   git merge --no-ff release/v0.2.0
   git push origin main
   ```

5. **Merge Back to Develop**
   ```bash
   git checkout develop
   git merge --no-ff release/v0.2.0
   git push origin develop
   git branch -d release/v0.2.0
   ```

## Best Practices

### General Guidelines

- **Commit frequently** - Logical, atomic commits are easier to review and revert if needed
- **Test before pushing** - Run linters, formatters, and tests locally
- **Keep branches focused** - One feature or fix per branch
- **Review your own code first** - Check for obvious issues before requesting review
- **Keep history clean** - Use interactive rebase to clean up work-in-progress commits before PR

### Useful Git Commands

```bash
# View branch history
git log --oneline --graph --all

# Sync with remote
git fetch origin
git rebase origin/develop

# Interactive rebase to squash commits
git rebase -i HEAD~5

# Cherry-pick specific commit
git cherry-pick <commit-sha>

# View unpushed commits
git log origin/develop..HEAD

# Stash work in progress
git stash
git stash pop
```

### Code Review Checklist

Before approving a PR:
- [ ] Code follows project conventions
- [ ] Commit messages are descriptive
- [ ] No sensitive data (secrets, tokens)
- [ ] Tests added/updated
- [ ] Documentation updated
- [ ] No unnecessary dependencies
- [ ] No performance regressions
- [ ] Copilot co-author trailer present

## Configuration

### Local Setup

```bash
# Run git configuration script
bash Scripts/git-config.sh

# Verify configuration
git config --list | grep -E "user\.|merge\."
```

### Git Hooks (Recommended)

Consider using pre-commit hooks to enforce commit message format:

```bash
# .git/hooks/prepare-commit-msg
# Validates commit message format
```

## Additional Resources

- [Conventional Commits](https://www.conventionalcommits.org/)
- [GitHub Flow](https://guides.github.com/introduction/flow/)
- [Pro Git Book](https://git-scm.com/book/en/v2)
- [Git Interactive Rebase](https://git-scm.com/book/en/v2/Git-Tools-Rewriting-History)
