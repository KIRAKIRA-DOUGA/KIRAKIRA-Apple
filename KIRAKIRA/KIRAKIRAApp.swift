//
//  KIRAKIRAApp.swift
//  KIRAKIRA
//
//  Created by Aira Sakuranomiya on 2025/11/8.
//

import SwiftUI

@main
struct KIRAKIRAApp: App {
    @State private var services: AppServices? = Self.isRunningUnitTests
        ? nil
        : AppServices(
            apiService: APIService(),
            credentialStore: KeychainCredentialStore()
        )

    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    var body: some Scene {
        WindowGroup {
            if let services {
                SceneRootView()
                    .environment(services)
            } else {
                Color.clear
            }
        }
    }
}
