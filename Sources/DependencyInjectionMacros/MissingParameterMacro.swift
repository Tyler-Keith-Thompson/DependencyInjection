//
//  MissingParameterMacro.swift
//  DependencyInjection
//

import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Backs the unavailable `@Injected(_:)`, `@ConstructorInjected(_:)` and `@LazyInjected(_:)`
/// overloads that take a parameterized factory without its parameter. The compiler reports the
/// overload's unavailable message; this expansion only keeps that the single error, by making the
/// property computed (so its type needs no initial value) and generating no peers.
public struct MissingParameterMacro: PeerMacro, AccessorMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        []
    }

    public static func expansion(
        of node: AttributeSyntax,
        providingAccessorsOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AccessorDeclSyntax] {
        guard InjectedProperty(declaration: declaration) != nil else { return [] }
        return [AccessorDeclSyntax("get { fatalError(\"unreachable: the factory's parameter is missing\") }")]
    }
}
