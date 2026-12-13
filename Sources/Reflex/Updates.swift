import AppKit
import CryptoKit
import Darwin
import Foundation
import Observation
import UniformTypeIdentifiers

struct SignedRelease: Codable, Equatable {
    let schema: Int
    let version: String
    let expires: Date
    let asset: URL
    let bytes: Int
    let sha256: String

    struct Envelope: Codable {
        let payload: Data
        let signature: Data
    }

    static let maxArtifact = 128 * 1024 * 1024

    static func verify(_ data: Data, key: Data, now: Date, installed: String) throws -> SignedRelease? {
        guard data.count <= 65_536, let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.signature.count == 64,
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
              publicKey.isValidSignature(envelope.signature, for: envelope.payload) else { throw UpdateError.signature }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let release = try? decoder.decode(Self.self, from: envelope.payload), release.schema == 1,
              release.expires > now, release.expires.timeIntervalSince(now) <= 100 * 86400,
              Self.safeURL(release.asset), release.asset.pathExtension.lowercased() == "dmg",
              (1...maxArtifact).contains(release.bytes), release.sha256.count == 64,
              release.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let remote = parts(release.version), let current = parts(installed) else { throw UpdateError.manifest }
        return current.lexicographicallyPrecedes(remote) ? release : nil
    }

    static func safeURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    static func permitsDownloadDestination(_ destination: URL, from origin: URL) -> Bool {
        guard safeURL(origin), safeURL(destination) else { return false }
        if destination.host == origin.host && (destination.port ?? 443) == (origin.port ?? 443) { return true }
        guard origin.host == "github.com", (origin.port ?? 443) == 443, (destination.port ?? 443) == 443 else {
            return false
        }
        let parts = origin.pathComponents
        guard parts.count == 7, parts[3] == "releases",
              parts[4] == "download" || (parts[4] == "latest" && parts[5] == "download") else { return false }
        return destination.host == "release-assets.githubusercontent.com" || destination.host == "objects.githubusercontent.com"
    }

    private static func parts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let values = parts.compactMap { part -> Int? in
            guard (1...6).contains(part.utf8.count), part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(part)
        }
        return values.count == 3 && parts.count == 3 ? values : nil
    }

    func verifyArtifact(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var size = 0
        var hash = SHA256()
        while let data = try handle.read(upToCount: 256 * 1024), !data.isEmpty {
            size += data.count
            guard size <= bytes else { throw UpdateError.artifact }
            hash.update(data: data)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard size == bytes, digest == sha256 else { throw UpdateError.artifact }
    }
}

private enum UpdateError: LocalizedError {
    case signature, manifest, artifact, transport
    var errorDescription: String? { AppLanguage.english(presentation) }

    var presentation: AppText {
        switch self {
        case .signature: "Update signature verification failed."
        case .manifest: "The signed update manifest is invalid or expired."
        case .artifact: "The downloaded disk image did not match its signed manifest."
        case .transport: "The update server did not return a valid HTTPS download."
        }
    }
}

private final class UpdateDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let url: URL
    private let maxBytes: Int
    private let complete: (Result<URL, Error>) -> Void
    private var delivered = false

    init(url: URL, maxBytes: Int, complete: @escaping (Result<URL, Error>) -> Void) {
        self.url = url
        self.maxBytes = maxBytes
        self.complete = complete
    }

    func start() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 180
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        session.downloadTask(with: url).resume()
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let next = request.url, SignedRelease.permitsDownloadDestination(next, from: url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > maxBytes || totalBytesExpectedToWrite > maxBytes { downloadTask.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200,
              let final = response.url, SignedRelease.permitsDownloadDestination(final, from: url),
              let size = try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maxBytes else { deliver(.failure(UpdateError.transport)); return }
        let copied = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.moveItem(at: location, to: copied)
            deliver(.success(copied))
        } catch { deliver(.failure(error)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { deliver(.failure(error)) }
    }

    private func deliver(_ result: Result<URL, Error>) {
        guard !delivered else { return }
        delivered = true
        complete(result)
    }
}

@Observable
final class UpdateController {
    private let manifestURL: URL?
    private let publicKey: Data?
    private var timer: Timer?
    private var notified = ""
    private let languagePreference: LanguagePreference
    private(set) var message: AppText?
    private(set) var release: SignedRelease?
    private(set) var working = false
    var configured: Bool { manifestURL != nil && publicKey != nil }

    init(bundle: Bundle = .main, languagePreference: LanguagePreference) {
        self.languagePreference = languagePreference
        manifestURL = (bundle.object(forInfoDictionaryKey: "ReflexUpdateManifest") as? String)
            .flatMap(URL.init(string:)).flatMap { SignedRelease.safeURL($0) ? $0 : nil }
        publicKey = (bundle.object(forInfoDictionaryKey: "ReflexUpdatePublicKey") as? String)
            .flatMap { Data(base64Encoded: $0) }.flatMap { $0.count == 32 ? $0 : nil }
        if !configured { message = "This build has no maintainer update feed." }
    }

    func setAutomatic(_ enabled: Bool) {
        timer?.invalidate()
        timer = nil
        guard enabled && configured else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in self?.check(automatic: true) }
        let last = UserDefaults.standard.object(forKey: "lastAutomaticUpdateCheck") as? Date ?? .distantPast
        if Date().timeIntervalSince(last) >= 86400 { check(automatic: true) }
    }

    func check(automatic: Bool = false) {
        guard !working, let manifestURL, let publicKey else { return }
        if automatic { UserDefaults.standard.set(Date(), forKey: "lastAutomaticUpdateCheck") }
        working = true
        release = nil
        message = "Checking the signed update feed…"
        let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        UpdateDownload(url: manifestURL, maxBytes: 65_536) { result in
            let checked = Result {
                let file = try result.get()
                defer { try? FileManager.default.removeItem(at: file) }
                return try SignedRelease.verify(Data(contentsOf: file), key: publicKey, now: Date(), installed: installed)
            }
            DispatchQueue.main.async {
                self.working = false
                switch checked {
                case let .success(release):
                    self.release = release
                    self.message = release.map { value -> AppText in "Reflex \(value.version) is available." } ?? "Reflex is up to date."
                    if automatic, let release, self.notified != release.version {
                        self.notified = release.version
                        let language = self.languagePreference.selected
                        let alert = NSAlert()
                        alert.messageText = language("Reflex \(release.version) is available.")
                        alert.informativeText = language("Open Reflex settings to download the verified disk image.")
                        alert.addButton(withTitle: language("OK"))
                        if NSApp.isActive, let window = NSApp.keyWindow {
                            alert.beginSheetModal(for: window)
                        } else {
                            NotificationCenter.default.post(name: .reflexUpdateAvailable, object: nil)
                        }
                    }
                case let .failure(error): self.message = (error as? UpdateError)?.presentation ?? "Update failed. \(error.localizedDescription)"
                }
            }
        }.start()
    }

    func download() {
        guard !working, let release, release.expires > Date() else { return }
        let panel = NSSavePanel()
        let language = languagePreference.selected
        panel.title = language("Save Verified Disk Image…")
        panel.prompt = language("Save")
        panel.nameFieldStringValue = "Reflex-\(release.version).dmg"
        panel.allowedContentTypes = [UTType(filenameExtension: "dmg") ?? .data]
        panel.begin { response in
            guard response == .OK, let destination = panel.url, !self.working else { return }
            self.working = true
            self.message = "Downloading and verifying the disk image…"
            UpdateDownload(url: release.asset, maxBytes: release.bytes) { result in
                let saved = Result {
                    let file = try result.get()
                    defer { try? FileManager.default.removeItem(at: file) }
                    try release.verifyArtifact(file)
                    let quarantine = "0081;\(String(Int(Date().timeIntervalSince1970), radix: 16));Reflex;"
                    let marked = file.withUnsafeFileSystemRepresentation { path in
                        quarantine.withCString { value in
                            setxattr(path, "com.apple.quarantine", value, strlen(value), 0, 0)
                        }
                    }
                    guard marked == 0 else { throw UpdateError.artifact }
                    // Copy a verified, quarantined image. Finder only reveals it.
                    let manager = FileManager.default
                    if manager.fileExists(atPath: destination.path) {
                        _ = try manager.replaceItemAt(destination, withItemAt: file, options: [.usingNewMetadataOnly])
                    } else {
                        try manager.moveItem(at: file, to: destination)
                    }
                }
                DispatchQueue.main.async {
                    self.working = false
                    switch saved {
                    case .success:
                        self.message = "Verified disk image saved."
                        NSWorkspace.shared.activateFileViewerSelecting([destination])
                    case let .failure(error): self.message = (error as? UpdateError)?.presentation ?? "Update failed. \(error.localizedDescription)"
                    }
                }
            }.start()
        }
    }
}

extension Notification.Name {
    static let reflexUpdateAvailable = Notification.Name("reflexUpdateAvailable")
}
