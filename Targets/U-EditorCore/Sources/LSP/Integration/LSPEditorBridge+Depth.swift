import Foundation

/// The language-server requests behind Peek Definition, call and type hierarchy, semantic highlighting, code lens
/// and code actions that run commands. Each returns an empty result when no server is attached or the server
/// doesn't support the request, so callers never have to handle errors.
extension LSPEditorBridge {
    /// The language server of the active file, if one is running.
    private func activeServer() async -> LSPClient? {
        guard let serverManager = serverManager, currentURI != nil, let language = currentLanguage else { return nil }
        return try? await serverManager.serverForLanguage(language)
    }

    /// What the server of the active file announced it can do.
    func serverFeatures() async -> LSPServerFeatures? {
        guard let server = await activeServer() else { return nil }
        return await server.features
    }

    // MARK: Peek and navigation

    /// Every definition of the symbol at `(line, character)` (Peek Definition shows all of them).
    func requestDefinitionTargets(line: Int, character: Int) async -> [LocationTarget] {
        guard let uri = currentURI, let server = await activeServer() else { return [] }
        do {
            let params = DefinitionParams(textDocument: TextDocumentIdentifier(uri: uri),
                                          position: Position(line: line, character: character))
            let response: DefinitionLocationsResponse = try await server.request(method: "textDocument/definition",
                                                                                  params: params)
            return response.locations
        } catch {
            return []
        }
    }

    // MARK: Code actions

    /// Fills in the edit of an action that came without one (`codeAction/resolve`); the action itself when the server
    /// can't or needn't resolve it.
    func resolveCodeAction(_ action: CodeAction, timeout: UInt64? = nil) async -> CodeAction {
        guard !action.isReady, let raw = action.raw, let server = await activeServer() else { return action }
        do {
            let response: CodeActionResolveResponse = try await server.request(method: "codeAction/resolve", params: raw,
                                                                                timeout: timeout)
            return response.action ?? action
        } catch {
            return action
        }
    }

    /// Runs a server command (`workspace/executeCommand`). The server usually answers with a `workspace/applyEdit`
    /// request, which `applyEditHandler` handles. True when the server accepted the command.
    func executeCommand(_ command: LSPCommand, timeout: UInt64? = nil) async -> Bool {
        guard let server = await activeServer() else { return false }
        do {
            let params = ExecuteCommandParams(command: command.command, arguments: command.arguments)
            let _: AnyCodable = try await server.request(method: "workspace/executeCommand", params: params,
                                                         timeout: timeout)
            return true
        } catch {
            return false
        }
    }

    /// The reply to the server's `workspace/applyEdit` request.
    func handleServerEdit(_ params: AnyCodable) async -> AnyCodable {
        guard let handler = applyEditHandler,
              let data = try? JSONEncoder().encode(params),
              let decoded = try? JSONDecoder().decode(ApplyEditParams.self, from: data),
              let edit = decoded.edit.edit else {
            return .object(["applied": .bool(false), "failureReason": .string("The editor can't apply this edit.")])
        }
        return .object(["applied": .bool(handler(edit))])
    }

    // MARK: Hierarchies

    /// The call or type hierarchy items of the symbol at `(line, character)` (usually one).
    func requestHierarchyRoots(_ kind: HierarchyKind, line: Int, character: Int) async -> [HierarchyItem] {
        guard let uri = currentURI, let server = await activeServer() else { return [] }
        let features = await server.features
        guard kind.isCallHierarchy ? features.callHierarchy : features.typeHierarchy else { return [] }
        do {
            let params = DefinitionParams(textDocument: TextDocumentIdentifier(uri: uri),
                                          position: Position(line: line, character: character))
            let response: HierarchyItemsResponse = try await server.request(method: kind.prepareMethod, params: params)
            return response.items
        } catch {
            return []
        }
    }

    /// The callers or callees of `item` (call hierarchy), or its supertypes or subtypes (type hierarchy).
    func requestHierarchyChildren(_ kind: HierarchyKind, of item: HierarchyItem) async -> [HierarchyItem] {
        guard let server = await activeServer() else { return [] }
        let params = HierarchyItemParams(item: item.raw)
        do {
            if kind.isCallHierarchy {
                let response: HierarchyCallsResponse = try await server.request(method: kind.expandMethod, params: params)
                return response.items
            }
            let response: HierarchyItemsResponse = try await server.request(method: kind.expandMethod, params: params)
            return response.items
        } catch {
            return []
        }
    }

    // MARK: Semantic tokens and code lens

    /// The semantic tokens of the whole active document with the legend that explains their types, or nil when the
    /// server has none.
    func requestSemanticTokens() async -> (data: [Int], legend: SemanticTokensLegend)? {
        guard let uri = currentURI, let server = await activeServer() else { return nil }
        let features = await server.features
        guard features.semanticTokensFull, let legend = features.semanticTokensLegend else { return nil }
        do {
            let params = DocumentParams(textDocument: TextDocumentIdentifier(uri: uri))
            let response: SemanticTokensResponse = try await server.request(method: "textDocument/semanticTokens/full",
                                                                            params: params)
            return (data: response.data, legend: legend)
        } catch {
            return nil
        }
    }

    /// The code lenses of the active document, with titles resolved for up to `maxResolved` lenses.
    func requestCodeLenses(maxResolved: Int = 60) async -> [CodeLensItem] {
        guard let uri = currentURI, let server = await activeServer() else { return [] }
        let features = await server.features
        guard features.codeLens else { return [] }
        do {
            let params = DocumentParams(textDocument: TextDocumentIdentifier(uri: uri))
            let response: CodeLensResponse = try await server.request(method: "textDocument/codeLens", params: params)
            var lenses: [CodeLensItem] = []
            var resolvedCount = 0
            for lens in response.lenses {
                if Task.isCancelled { break }
                if lens.title != nil || !features.codeLensResolve || resolvedCount >= maxResolved {
                    lenses.append(lens)
                    continue
                }
                resolvedCount += 1
                let resolved: CodeLensResolveResponse? = try? await server.request(method: "codeLens/resolve",
                                                                                   params: lens.raw, timeout: 5)
                lenses.append(resolved?.lens ?? lens)
            }
            return lenses
        } catch {
            return []
        }
    }
}
