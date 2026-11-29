//
//  AutoRegisterMacro.swift
//  DependencyInjection
//
//  DI-16 spike: `@AutoRegister(Container.x)` on a function writes a LinkerSets record holding a
//  `LinkedRegistration` of that factory and function.
//

import LinkerSetsMacroSupport
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct AutoRegisterMacro: PeerMacro {
    /// `"dilr"`, the kind `LinkedRegistrations.kind` reads.
    static let kind: UInt32 = 0x6469_6C72

    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let function = declaration.as(FunctionDeclSyntax.self) else {
            throw DiagnosticsError(diagnostics: [Diagnostic(node: declaration, message: AutoRegisterDiagnostic.notAFunction)])
        }
        guard function.signature.parameterClause.parameters.isEmpty else {
            throw DiagnosticsError(diagnostics: [Diagnostic(node: function.signature.parameterClause, message: AutoRegisterDiagnostic.hasParameters)])
        }
        guard function.genericParameterClause == nil else {
            throw DiagnosticsError(diagnostics: [Diagnostic(node: function, message: AutoRegisterDiagnostic.generic)])
        }
        guard function.signature.returnClause != nil else {
            throw DiagnosticsError(diagnostics: [Diagnostic(node: function.signature, message: AutoRegisterDiagnostic.noReturnType)])
        }
        guard case .argumentList(let arguments) = node.arguments, let factory = arguments.first?.expression else {
            throw DiagnosticsError(diagnostics: [Diagnostic(node: node, message: AutoRegisterDiagnostic.noFactory)])
        }
        // A static function is a member. Before swift-syntax 600 there's no lexical context, so an
        // instance member isn't seen here; the compiler refuses it in the expansion instead.
        let isStatic = function.modifiers.contains(where: { ["static", "class"].contains($0.name.text) })
        let isMember = isStatic || Self.isMember(in: context)
        if isMember, !isStatic {
            throw DiagnosticsError(diagnostics: [Diagnostic(node: function, message: AutoRegisterDiagnostic.instanceMember)])
        }

        let kind = "0x" + String(kind, radix: 16, uppercase: true)
        let name = function.name.trimmed
        let record: DeclSyntax = """
            private enum \(context.makeUniqueName("autoRegister")) {
                #_dependencyInjectionRecord(kind: \(raw: kind), storing: DependencyInjection.LinkedRegistration(\(factory.trimmed), \(name)))
            }
            """
        // One registration per factory per linked image: a second @AutoRegister of the same
        // factory expression defines the same symbol, which the compiler (one module) or linker
        // (one image) refuses. The run-time check covers dylibs and dlopen.
        let symbol = "$dependencyinjection_autoregister_" + factory.trimmedDescription.utf8.map { String($0, radix: 16) }.joined()
        let staticKeyword = isMember ? "static " : ""
        let key: DeclSyntax = "@_silgen_name(\(literal: symbol)) @used nonisolated \(raw: staticKeyword)func \(context.makeUniqueName("autoRegisterKey"))() {}"
        return [record, key]
    }

    private static func isMember(in context: some MacroExpansionContext) -> Bool {
        #if canImport(SwiftSyntax600)
        return context.lexicalContext.contains { !$0.is(CodeBlockItemListSyntax.self) && !$0.is(SourceFileSyntax.self) }
        #else
        return false
        #endif
    }
}

/// `#_dependencyInjectionRecord(kind:storing:)`: LinkerSets' record expansion under
/// DependencyInjection's own name, so users' modules need LinkerSetsRuntime, not LinkerSets' plugin.
public enum DependencyInjectionRecordMacro: DeclarationMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        try LinkerSetRecordMacro.expansion(of: node, in: context)
    }
}

enum AutoRegisterDiagnostic: String, DiagnosticMessage {
    case notAFunction
    case hasParameters
    case generic
    case noReturnType
    case noFactory
    case instanceMember

    var message: String {
        switch self {
        case .notAFunction: "@AutoRegister goes on a function that builds the factory's dependency"
        case .hasParameters: "@AutoRegister's function takes no parameters; resolve what it needs inside it"
        case .generic: "@AutoRegister can't register a generic function"
        case .noReturnType: "@AutoRegister's function returns the factory's dependency type"
        case .noFactory: "@AutoRegister names the factory it registers, as in @AutoRegister(Container.myThing)"
        case .instanceMember: "@AutoRegister goes on a free function or a static function"
        }
    }

    var diagnosticID: MessageID { MessageID(domain: "DependencyInjectionMacros", id: rawValue) }
    var severity: DiagnosticSeverity { .error }
}
