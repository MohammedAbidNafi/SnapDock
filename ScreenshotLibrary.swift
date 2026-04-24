//
//  ScreenshotLibrary.swift
//  SnapDock
//
//  Created by Mohammed Abid nafi on 16/4/26.
//

import AppKit
import Combine
import Foundation

struct ScreenshotItem: Identifiable {
    let id: String
    let url: URL
    let image: NSImage
    let capturedAt: Date
    let fileSize: Int
    let sourceName: String
}

@MainActor
final class ScreenshotLibrary: ObservableObject {
    @Published private(set) var latest: ScreenshotItem?
    @Published private(set) var status = "Watching for screenshots."
    @Published private(set) var isWatching = false
    @Published private(set) var isFloatingThumbnailEnabled = true

    private let monitor: DesktopScreenshotMonitor
    private var latestSignature: ScreenshotSignature?
    private var pollingTimer: Timer?
    private var lastProcessedPasteboardChangeCount = NSPasteboard.general.changeCount

    init(startMonitoring: Bool = true) {
        monitor = DesktopScreenshotMonitor()
        isFloatingThumbnailEnabled = Self.readFloatingThumbnailEnabled()
        loadMostRecentScreenshot(shouldCopyToClipboard: false)

        guard startMonitoring else {
            status = "Preview mode."
            return
        }

        monitor.onChange = { [weak self] in
            self?.scheduleDelayedLoads()
        }

        pollingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshFromAllSources(shouldCopyToClipboard: true)
            }
        }

        do {
            try monitor.start()
            isWatching = true
            status = "Watching for screenshots."
        } catch {
            isWatching = true
            status = "Polling for screenshots."
        }
    }

    func copyLatestToClipboard() {
        guard let latest else {
            status = "No screenshot to copy yet."
            return
        }

        copyToClipboard(latest)
    }

    func openLatestInPreview() {
        guard let latest else {
            status = "No screenshot to mark up yet."
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        let previewURL = URL(fileURLWithPath: "/System/Applications/Preview.app")

        NSWorkspace.shared.open([latest.url], withApplicationAt: previewURL, configuration: configuration) { _, error in
            Task { @MainActor [weak self] in
                if let error {
                    self?.status = "Could not open Preview: \(error.localizedDescription)"
                } else {
                    self?.status = "Opened in Preview for markup."
                }
            }
        }
    }

    func refreshLatest() {
        refreshFromAllSources(shouldCopyToClipboard: false, forceReload: true)
    }

    func toggleFloatingThumbnail() {
        setFloatingThumbnailEnabled(!isFloatingThumbnailEnabled)
    }

    private func setFloatingThumbnailEnabled(_ enabled: Bool) {
        guard let defaults = UserDefaults(suiteName: "com.apple.screencapture") else {
            status = "Could not open screenshot settings."
            return
        }

        defaults.set(enabled, forKey: "show-thumbnail")
        defaults.synchronize()
        isFloatingThumbnailEnabled = enabled
        restartSystemUIServer()
        status = enabled
            ? "macOS screenshot preview enabled."
            : "macOS screenshot preview disabled."
    }

    private func refreshFromAllSources(shouldCopyToClipboard: Bool, forceReload: Bool = false) {
        if loadPasteboardScreenshot(forceReload: forceReload) {
            return
        }

        loadMostRecentScreenshot(shouldCopyToClipboard: shouldCopyToClipboard, forceReload: forceReload)
    }

    private func loadMostRecentScreenshot(shouldCopyToClipboard: Bool) {
        loadMostRecentScreenshot(shouldCopyToClipboard: shouldCopyToClipboard, forceReload: false)
    }

    private func scheduleDelayedLoads() {
        Task { @MainActor in
            for delay in [0, 100_000_000, 300_000_000, 900_000_000] {
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay))
                }
                refreshFromAllSources(shouldCopyToClipboard: true)
            }
        }
    }

    private func loadPasteboardScreenshot(forceReload: Bool) -> Bool {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount

        guard forceReload || changeCount != lastProcessedPasteboardChangeCount else {
            return false
        }

        lastProcessedPasteboardChangeCount = changeCount

        guard let image = pasteboardImage(from: pasteboard),
              let url = writeCachedClipboardScreenshot(image) else {
            return false
        }

        let capturedAt = Date()
        let fileSize = fileSize(for: url)
        let item = ScreenshotItem(
            id: "pasteboard-\(changeCount)-\(capturedAt.timeIntervalSinceReferenceDate)",
            url: url,
            image: image,
            capturedAt: capturedAt,
            fileSize: fileSize,
            sourceName: "Clipboard screenshot"
        )

        latest = item
        latestSignature = ScreenshotSignature(path: item.id, modifiedAt: capturedAt, fileSize: fileSize)
        status = "Loaded screenshot from clipboard."
        return true
    }

    private func loadMostRecentScreenshot(shouldCopyToClipboard: Bool, forceReload: Bool) {
        guard let url = mostRecentScreenshotURL() else {
            if latest == nil {
                status = "Take a screenshot to get started."
            }
            return
        }

        let signature = screenshotSignature(for: url)

        guard forceReload || signature != latestSignature else {
            return
        }

        guard let image = NSImage(contentsOf: url) else {
            status = "Found a screenshot, but could not read it yet."
            return
        }

        let capturedAt = fileDate(for: url)
        let fileSize = fileSize(for: url)
        let item = ScreenshotItem(
            id: "\(url.path)-\(capturedAt.timeIntervalSinceReferenceDate)-\(fileSize)",
            url: url,
            image: image,
            capturedAt: capturedAt,
            fileSize: fileSize,
            sourceName: url.lastPathComponent
        )
        latest = item
        latestSignature = signature

        if shouldCopyToClipboard {
            copyToClipboard(item)
        } else {
            status = "Latest screenshot loaded."
        }
    }

    private func copyToClipboard(_ item: ScreenshotItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([item.image])
        lastProcessedPasteboardChangeCount = pasteboard.changeCount
        status = "Copied latest screenshot to clipboard."
    }

    private func pasteboardImage(from pasteboard: NSPasteboard) -> NSImage? {
        if let image = NSImage(pasteboard: pasteboard) {
            return image
        }

        guard let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] else {
            return nil
        }

        return fileURLs.lazy
            .filter(isLikelyScreenshot)
            .compactMap { NSImage(contentsOf: $0) }
            .first
    }

    private func writeCachedClipboardScreenshot(_ image: NSImage) -> URL? {
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }

        let cacheDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("SnapDock", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let url = cacheDirectory.appendingPathComponent("Clipboard Screenshot.png")
            try pngData.write(to: url, options: [.atomic])
            return url
        } catch {
            status = "Could not cache clipboard screenshot."
            return nil
        }
    }

    private func mostRecentScreenshotURL() -> URL? {
        let keys: Set<URLResourceKey> = [
            .contentModificationDateKey,
            .creationDateKey,
            .fileSizeKey,
            .isRegularFileKey
        ]

        let contents = screenshotSearchRoots().flatMap { root in
            screenshotURLs(in: root, resourceKeys: keys)
        }

        if contents.isEmpty, latest == nil {
            status = "Take a screenshot to get started."
        }

        return contents
            .filter(isLikelyScreenshot)
            .max { lhs, rhs in
                let lhsDate = fileDate(for: lhs)
                let rhsDate = fileDate(for: rhs)

                if lhsDate == rhsDate {
                    return fileSize(for: lhs) < fileSize(for: rhs)
                }

                return lhsDate < rhsDate
            }
    }

    private func screenshotSearchRoots() -> [URL] {
        var roots: [URL] = []

        if let screenCaptureLocation = screenCaptureLocationURL() {
            roots.append(screenCaptureLocation)
        }

        if let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first {
            roots.append(desktopURL)
        }

        roots.append(URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("TemporaryItems"))

        var seen = Set<String>()
        return roots.filter { url in
            let path = url.standardizedFileURL.path
            guard !seen.contains(path) else {
                return false
            }
            seen.insert(path)
            return true
        }
    }

    private func screenshotURLs(in root: URL, resourceKeys: Set<URLResourceKey>) -> [URL] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: root.path) else {
            return []
        }

        let isTempRoot = root.path.contains("/TemporaryItems")

        if isTempRoot {
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                return []
            }

            return enumerator.compactMap { $0 as? URL }
        }

        return (try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [.skipsHiddenFiles]
        )) ?? []
    }

    private func screenCaptureLocationURL() -> URL? {
        guard let location = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
              !location.isEmpty else {
            return nil
        }

        let expandedLocation = (location as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expandedLocation, isDirectory: true)
    }

    private static func readFloatingThumbnailEnabled() -> Bool {
        guard let defaults = UserDefaults(suiteName: "com.apple.screencapture"),
              defaults.object(forKey: "show-thumbnail") != nil else {
            return true
        }

        return defaults.bool(forKey: "show-thumbnail")
    }

    private func restartSystemUIServer() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["SystemUIServer"]

        do {
            try process.run()
        } catch {
            status = "Disable applied. Log out and back in if the thumbnail still appears."
        }
    }

    private func isLikelyScreenshot(_ url: URL) -> Bool {
        let allowedExtensions = ["png", "jpg", "jpeg", "heic", "tiff"]
        guard allowedExtensions.contains(url.pathExtension.lowercased()) else {
            return false
        }

        let filename = url.deletingPathExtension().lastPathComponent.lowercased()
        return filename.contains("screenshot") || filename.contains("screen shot")
    }

    private func fileDate(for url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.contentModificationDate ?? values?.creationDate ?? .distantPast
    }

    private func fileSize(for url: URL) -> Int {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize ?? 0
    }

    private func screenshotSignature(for url: URL) -> ScreenshotSignature {
        ScreenshotSignature(
            path: url.standardizedFileURL.path,
            modifiedAt: fileDate(for: url),
            fileSize: fileSize(for: url)
        )
    }
}

private struct ScreenshotSignature: Equatable {
    let path: String
    let modifiedAt: Date
    let fileSize: Int
}

final class DesktopScreenshotMonitor {
    var onChange: (() -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: CInt = -1

    func start() throws {
        guard source == nil else {
            return
        }

        guard let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else {
            throw CocoaError(.fileNoSuchFile)
        }

        fileDescriptor = open(desktopURL.path, O_EVTONLY)
        guard fileDescriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .extend, .attrib, .rename],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            self?.onChange?()
        }

        source.setCancelHandler { [weak self] in
            guard let self else { return }
            close(fileDescriptor)
            fileDescriptor = -1
        }

        self.source = source
        source.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
    }
}
