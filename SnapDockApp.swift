//
//  SnapDockApp.swift
//  SnapDock
//
//  Created by Mohammed Abid nafi on 16/4/26.
//

import SwiftUI

@main
struct SnapDockApp: App {
    @StateObject private var library = ScreenshotLibrary()

    var body: some Scene {
        MenuBarExtra("SnapDock", systemImage: "camera.viewfinder") {
            ContentView(library: library)
        }
        .menuBarExtraStyle(.window)
    }
}
