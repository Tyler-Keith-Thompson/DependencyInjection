//
//  MacroDefinition.swift
//  DependencyInjection
//
//  Created by Tyler Thompson on 7/27/25.
//

import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct MyProjectMacros: CompilerPlugin {
    var providingMacros: [Macro.Type] = [
        InjectedSyncMacro.self,
        InjectedSyncThrowingMacro.self,
        InjectedAsyncMacro.self,
        InjectedAsyncThrowingMacro.self,
        ConstructorInjectedSyncMacro.self,
        ConstructorInjectedSyncThrowingMacro.self,
        ConstructorInjectedAsyncMacro.self,
        ConstructorInjectedAsyncThrowingMacro.self,
        LazyInjectedSyncMacro.self,
        LazyInjectedSyncThrowingMacro.self,
        LazyInjectedAsyncMacro.self,
        LazyInjectedAsyncThrowingMacro.self,
        LazyRegisterMacro.self,
        AutoRegisterSyncMacro.self,
        AutoRegisterSyncThrowingMacro.self,
        AutoRegisterAsyncMacro.self,
        AutoRegisterAsyncThrowingMacro.self,
        AutoRegisterParameterizedSyncMacro.self,
        AutoRegisterParameterizedSyncThrowingMacro.self,
        AutoRegisterParameterizedAsyncMacro.self,
        AutoRegisterParameterizedAsyncThrowingMacro.self,
        MissingParameterMacro.self,
    ]
}
