//
//  KIRAKIRAApp.swift
//  KIRAKIRA
//
//  Created by Aira Sakuranomiya on 2025/11/8.
//

import SwiftUI

@main
struct KIRAKIRAApp: App {
    @State private var services = AppServices(
        apiService: APIService(),
        credentialStore: KeychainCredentialStore()
    )

    var body: some Scene {
        WindowGroup {
            SceneRootView()
                .environment(services)
        }
    }
}
