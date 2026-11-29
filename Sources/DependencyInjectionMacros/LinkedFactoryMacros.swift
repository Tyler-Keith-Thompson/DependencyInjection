//
//  LinkedFactoryMacros.swift
//  DependencyInjection
//
//  `@LazyRegister` declares a factory whose production resolver another module supplies with
//  `@AutoRegister`. Both sides name one symbol, `DependencyInjection.AutoRegister(<name>)`: the
//  declaration references it without defining it, and `@AutoRegister` defines it. A program that
//  links the declaration without a registration fails to link (undefined symbol), and one with
//  two registrations fails to link too (duplicate symbol).
//

import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// The four factory variants, by the effects their resolvers have.
enum LinkedFactoryVariant: String, CaseIterable {
    case sync = "SyncFactory"
    case syncThrowing = "SyncThrowingFactory"
    case async = "AsyncFactory"
    case asyncThrowing = "AsyncThrowingFactory"

    var isAsync: Bool { self == .async || self == .asyncThrowing }
    var isThrowing: Bool { self == .syncThrowing || self == .asyncThrowing }

    /// `async throws`, `throws`, `async` or nothing, as written before a function's `->`.
    var effects: String {
        [isAsync ? "async" : nil, isThrowing ? "throws" : nil].compactMap { $0 }.joined(separator: " ")
    }

    /// `try await `, `try `, `await ` or nothing, for a call whose effects are given.
    static func callPrefix(async: Bool, throwing: Bool) -> String {
        (throwing ? "try " : "") + (async ? "await " : "")
    }
}

enum LinkedFactoryNames {
    /// The one symbol both sides name. Readable, because it's what the linker prints.
    static func symbol(for name: String) -> String { "DependencyInjection.AutoRegister(\(name))" }
    static func dependencyAlias(for name: String) -> String { "__LinkedDependency_" + name }
    static func resolverNamespace(for name: String) -> String { "__LinkedResolver_" + name }
    static func storage(for name: String) -> String { "_" + name }
}

struct LinkedFactoryDiagnostic: DiagnosticMessage {
    let id: String
    let message: String
    var diagnosticID: MessageID { MessageID(domain: "DependencyInjectionMacros", id: id) }
    var severity: DiagnosticSeverity { .error }

    static func error(_ node: some SyntaxProtocol, _ id: String, _ message: String) -> DiagnosticsError {
        DiagnosticsError(diagnostics: [Diagnostic(node: Syntax(node), message: LinkedFactoryDiagnostic(id: id, message: message))])
    }
}

// MARK: - @LazyRegister

/// `@LazyRegister(scope:) static var name: <Variant><Dependency>`.
///
/// Expands to a computed `name` over `_name`, a factory whose resolver calls the undefined
/// `DependencyInjection.AutoRegister(name)`, and a typealias for the dependency type that
/// `@AutoRegister` checks its function against.
public struct LazyRegisterMacro: AccessorMacro, PeerMacro {
    struct Declaration {
        let name: String
        let variant: LinkedFactoryVariant
        let factoryType: String
        let dependency: String
        let access: String
    }

    static func declaration(of node: AttributeSyntax, _ declaration: some DeclSyntaxProtocol) throws -> Declaration {
        guard let variable = declaration.as(VariableDeclSyntax.self) else {
            throw LinkedFactoryDiagnostic.error(declaration, "lazyRegisterNotAVariable", "@LazyRegister goes on a 'static var' whose type is the factory, for example 'static var logger: SyncFactory<any Logger>'")
        }
        guard variable.bindingSpecifier.tokenKind == .keyword(.var) else {
            throw LinkedFactoryDiagnostic.error(variable.bindingSpecifier, "lazyRegisterLet", "@LazyRegister needs 'static var', not 'let': a macro can't give a 'let' its value")
        }
        guard variable.modifiers.contains(where: { $0.name.tokenKind == .keyword(.static) }) else {
            throw LinkedFactoryDiagnostic.error(variable, "lazyRegisterNotStatic", "@LazyRegister goes on a 'static var'")
        }
        guard variable.bindings.count == 1, let binding = variable.bindings.first,
              let pattern = binding.pattern.as(IdentifierPatternSyntax.self) else {
            throw LinkedFactoryDiagnostic.error(variable, "lazyRegisterOneName", "@LazyRegister declares one factory per 'static var'")
        }
        guard binding.initializer == nil, binding.accessorBlock == nil else {
            throw LinkedFactoryDiagnostic.error(binding, "lazyRegisterHasValue", "@LazyRegister supplies the factory; remove the initial value or accessors")
        }
        guard let type = binding.typeAnnotation?.type.as(IdentifierTypeSyntax.self),
              let variant = LinkedFactoryVariant(rawValue: type.name.text),
              let dependency = type.genericArgumentClause?.arguments.first?.argument.trimmedDescription else {
            throw LinkedFactoryDiagnostic.error(binding, "lazyRegisterType", "@LazyRegister needs the factory type written out: SyncFactory<T>, SyncThrowingFactory<T>, AsyncFactory<T> or AsyncThrowingFactory<T>")
        }
        let accessKeywords: Set<String> = ["public", "package", "internal", "fileprivate", "private", "open"]
        let access = variable.modifiers.first(where: { accessKeywords.contains($0.name.text) })?.name.text ?? ""
        return Declaration(name: pattern.identifier.text, variant: variant, factoryType: type.trimmedDescription, dependency: dependency, access: access == "open" ? "public" : access)
    }

    public static func expansion(
        of node: AttributeSyntax,
        providingAccessorsOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AccessorDeclSyntax] {
        // The peer expansion reports what's wrong; this one just declines.
        guard let declaration = try? Self.declaration(of: node, declaration) else { return [] }
        return ["get { \(raw: LinkedFactoryNames.storage(for: declaration.name)) }"]
    }

    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        let declaration = try Self.declaration(of: node, declaration)
        let name = declaration.name
        let scope = node.arguments?.as(LabeledExprListSyntax.self)?
            .first(where: { $0.label?.text == "scope" })?.expression.trimmedDescription ?? ".unique"
        let access = declaration.access.isEmpty ? "" : declaration.access + " "
        let effects = declaration.variant.effects.isEmpty ? "" : declaration.variant.effects + " "
        let call = LinkedFactoryVariant.callPrefix(async: declaration.variant.isAsync, throwing: declaration.variant.isThrowing)
        let namespace = LinkedFactoryNames.resolverNamespace(for: name)
        return [
            "\(raw: access)typealias \(raw: LinkedFactoryNames.dependencyAlias(for: name)) = \(raw: declaration.dependency)",
            """
            enum \(raw: namespace) {
                @_silgen_name(\(literal: LinkedFactoryNames.symbol(for: name)))
                static func resolve() \(raw: effects)-> \(raw: declaration.dependency)
            }
            """,
            "private static let \(raw: LinkedFactoryNames.storage(for: name)): \(raw: declaration.factoryType) = Factory(scope: \(raw: scope)) { \(raw: call)\(raw: namespace).resolve() }",
        ]
    }
}

// MARK: - @AutoRegister

/// `@AutoRegister(Container.name)` on a function: defines `DependencyInjection.AutoRegister(name)`
/// to call the function, with the dependency type the `@LazyRegister` declaration aliased, so a
/// function returning another type fails to compile here.
enum AutoRegisterExpansion {
    static func expansion(
        variant: LinkedFactoryVariant,
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let function = declaration.as(FunctionDeclSyntax.self) else {
            throw LinkedFactoryDiagnostic.error(declaration, "autoRegisterNotAFunction", "@AutoRegister goes on a function that builds the factory's dependency")
        }
        guard function.signature.parameterClause.parameters.isEmpty else {
            throw LinkedFactoryDiagnostic.error(function.signature.parameterClause, "autoRegisterParameters", "@AutoRegister's function takes no parameters; resolve what it needs inside it")
        }
        guard function.genericParameterClause == nil else {
            throw LinkedFactoryDiagnostic.error(function, "autoRegisterGeneric", "@AutoRegister can't register a generic function")
        }
        guard function.signature.returnClause != nil else {
            throw LinkedFactoryDiagnostic.error(function.signature, "autoRegisterNoReturn", "@AutoRegister's function returns the factory's dependency")
        }
        // The registration's symbol must be visible to the module that declares the factory, so
        // it's written beside the function as a public declaration. Inside a type it would take
        // that type's access: hidden for an internal type, which links in debug, fails in release
        // and lets a duplicate through. Free functions only. Instance methods are caught here
        // only from swift-syntax 600 (lexical context); before it the compiler refuses the call.
        if function.modifiers.contains(where: { $0.name.text == "static" || $0.name.text == "class" }) || isMember(in: context) {
            throw LinkedFactoryDiagnostic.error(function, "autoRegisterMember", "@AutoRegister goes on a free function at file scope, not a member of a type")
        }
        let isAsync = function.signature.effectSpecifiers?.asyncSpecifier != nil
        #if canImport(SwiftSyntax600)
        let isThrowing = function.signature.effectSpecifiers?.throwsClause != nil
        #else
        let isThrowing = function.signature.effectSpecifiers?.throwsSpecifier != nil
        #endif
        if isAsync, !variant.isAsync {
            throw LinkedFactoryDiagnostic.error(function.signature, "autoRegisterAsync", "@AutoRegister's function is async, but \(variant.rawValue)'s resolver isn't; declare the factory as AsyncFactory or AsyncThrowingFactory")
        }
        if isThrowing, !variant.isThrowing {
            throw LinkedFactoryDiagnostic.error(function.signature, "autoRegisterThrows", "@AutoRegister's function throws, but \(variant.rawValue)'s resolver can't; declare the factory as SyncThrowingFactory or AsyncThrowingFactory")
        }
        guard case .argumentList(let arguments) = node.arguments, let factory = arguments.first?.expression else {
            throw LinkedFactoryDiagnostic.error(node, "autoRegisterNoFactory", "@AutoRegister names the factory it registers, as in @AutoRegister(Container.myThing)")
        }
        let base: String
        let name: String
        if let member = factory.as(MemberAccessExprSyntax.self), let memberBase = member.base {
            base = memberBase.trimmedDescription + "."
            name = member.declName.baseName.text
        } else if let reference = factory.as(DeclReferenceExprSyntax.self) {
            base = ""
            name = reference.baseName.text
        } else {
            throw LinkedFactoryDiagnostic.error(factory, "autoRegisterFactoryExpression", "@AutoRegister names a factory declared with @LazyRegister, as in @AutoRegister(Container.myThing)")
        }
        let effects = variant.effects.isEmpty ? "" : variant.effects + " "
        let call = LinkedFactoryVariant.callPrefix(async: isAsync, throwing: isThrowing)
        // A static function of an enum on both sides, so the two have the same calling convention
        // (an enum's metatype is empty and passes nothing). `@used`, because nothing
        // in this module calls it: without it an optimized build drops it before the link. `public`, so the
        // symbol isn't hidden: SwiftPM prelinks each module (`ld -r`), which makes hidden symbols
        // local, and another module's reference then can't find it. The factory is in another
        // module, so its dependency alias is public already.
        return [
            """
            public enum \(context.makeUniqueName("autoRegister")) {
                @_silgen_name(\(literal: LinkedFactoryNames.symbol(for: name))) @used
                public static func resolve() \(raw: effects)-> \(raw: base)\(raw: LinkedFactoryNames.dependencyAlias(for: name)) {
                    \(raw: call)\(function.name.trimmed)()
                }
            }
            """,
        ]
    }
}

extension AutoRegisterExpansion {
    static func isMember(in context: some MacroExpansionContext) -> Bool {
        #if canImport(SwiftSyntax600)
        return !context.lexicalContext.isEmpty
        #else
        return false
        #endif
    }
}

public struct AutoRegisterSyncMacro: PeerMacro {
    public static func expansion(of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol, in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        try AutoRegisterExpansion.expansion(variant: .sync, of: node, providingPeersOf: declaration, in: context)
    }
}

public struct AutoRegisterSyncThrowingMacro: PeerMacro {
    public static func expansion(of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol, in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        try AutoRegisterExpansion.expansion(variant: .syncThrowing, of: node, providingPeersOf: declaration, in: context)
    }
}

public struct AutoRegisterAsyncMacro: PeerMacro {
    public static func expansion(of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol, in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        try AutoRegisterExpansion.expansion(variant: .async, of: node, providingPeersOf: declaration, in: context)
    }
}

public struct AutoRegisterAsyncThrowingMacro: PeerMacro {
    public static func expansion(of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol, in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        try AutoRegisterExpansion.expansion(variant: .asyncThrowing, of: node, providingPeersOf: declaration, in: context)
    }
}
