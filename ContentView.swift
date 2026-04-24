//
//  ContentView.swift
//  SnapDock
//
//  Created by Mohammed Abid nafi on 16/4/26.
//

import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var library: ScreenshotLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if let screenshot = library.latest {
                screenshotPreview(screenshot)
                actions(for: screenshot)
            } else {
                emptyState
            }

            screenshotInstantToggle

            Divider()

            HStack(spacing: 8) {
                Image(systemName: library.isWatching ? "eye" : "eye.slash")
                    .foregroundStyle(library.isWatching ? .green : .secondary)
                Text(library.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(width: 320)
        .padding(16)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("SnapDock")
                .font(.headline)
            Text("Your latest screenshot is ready when you are.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("Take a screenshot and it will appear here.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private var screenshotInstantToggle: some View {
        Button {
            library.toggleFloatingThumbnail()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: library.isFloatingThumbnailEnabled ? "circle" : "checkmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(library.isFloatingThumbnailEnabled ? Color.secondary : Color.green)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Make Screenshot Instant")
                        .font(.subheadline.weight(.semibold))
                    Text("Turns off macOS preview")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func screenshotPreview(_ screenshot: ScreenshotItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(nsImage: screenshot.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: 210)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(.quaternary, lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(screenshot.sourceName)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(screenshot.capturedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func actions(for screenshot: ScreenshotItem) -> some View {
        HStack(spacing: 8) {
            Button {
                library.copyLatestToClipboard()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }

            Button {
                library.refreshLatest()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }

            Button {
                library.openLatestInPreview()
            } label: {
                Label("Markup", systemImage: "pencil.tip.crop.circle")
            }

            ShareLink(item: screenshot.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
