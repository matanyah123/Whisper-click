//
//  WhisperModelManager.swift
//  leanring-buddy
//
//  Downloads, verifies, selects, and locates local Whisper model files.
//

import CryptoKit
import Foundation
import Combine

enum WhisperModelManagerError: LocalizedError {
    case downloadInProgress
    case checksumMismatch
    case selectedModelMissing
    case applicationSupportUnavailable

    var errorDescription: String? {
        switch self {
        case .downloadInProgress:
            return "A model download is already in progress."
        case .checksumMismatch:
            return "The downloaded model did not pass verification."
        case .selectedModelMissing:
            return "The selected Whisper model is not installed."
        case .applicationSupportUnavailable:
            return "WhisperClick could not access Application Support."
        }
    }
}

private struct ModelVerificationCacheKey: Hashable {
    let path: String
    let fileSize: UInt64
    let modificationDate: Date
    let expectedHash: String
}

private final class ModelDirectoryMonitor {
    let fileDescriptor: CInt
    let source: DispatchSourceFileSystemObject

    init(fileDescriptor: CInt, source: DispatchSourceFileSystemObject) {
        self.fileDescriptor = fileDescriptor
        self.source = source
    }
}

@MainActor
final class WhisperModelManager: ObservableObject {
    private static let selectedModelIdentifierKey = "clicky.selectedWhisperModelIdentifier"

    @Published private(set) var selectedModelIdentifier: WhisperModelIdentifier
    @Published private(set) var installedModelIdentifiers: Set<WhisperModelIdentifier> = []
    @Published private(set) var verifiedModelIdentifiers: Set<WhisperModelIdentifier> = []
    @Published private(set) var isDownloadingModel = false
    @Published private(set) var downloadingModelIdentifier: WhisperModelIdentifier?
    @Published private(set) var lastDownloadErrorMessage: String?

    private let fileManager = FileManager.default
    private var modelVerificationCache: [ModelVerificationCacheKey: Bool] = [:]
    private var modelDirectoryMonitors: [ModelDirectoryMonitor] = []

    init() {
        let storedIdentifierRawValue = UserDefaults.standard.string(forKey: Self.selectedModelIdentifierKey)
        selectedModelIdentifier = storedIdentifierRawValue
            .flatMap(WhisperModelIdentifier.init(rawValue:))
            ?? WhisperModelCatalog.defaultModelIdentifier
    }

    var selectedModelDefinition: WhisperModelDefinition {
        WhisperModelCatalog.modelDefinition(for: selectedModelIdentifier)
    }

    var selectedModelURL: URL? {
        installedModelURL(for: selectedModelDefinition)
    }

    var isSelectedModelInstalled: Bool {
        installedModelIdentifiers.contains(selectedModelIdentifier)
    }

    var isSelectedModelVerified: Bool {
        verifiedModelIdentifiers.contains(selectedModelIdentifier)
    }

    func refreshInstalledModels() {
        migrateLegacyModelsIfNeeded()

        let installedModelIdentifiers = Set(
            WhisperModelCatalog.allModels.compactMap { modelDefinition in
                installedModelURL(for: modelDefinition) != nil
                    ? modelDefinition.identifier
                    : nil
            }
        )

        self.installedModelIdentifiers = installedModelIdentifiers
    }

    func verifyInstalledModels() async {
        refreshInstalledModels()

        var updatedVerifiedModelIdentifiers = Set<WhisperModelIdentifier>()

        for modelDefinition in WhisperModelCatalog.allModels {
            guard installedModelIdentifiers.contains(modelDefinition.identifier) else { continue }
            guard let installedModelURL = installedModelURL(for: modelDefinition) else { continue }

            if await modelFile(at: installedModelURL, matches: modelDefinition) {
                updatedVerifiedModelIdentifiers.insert(modelDefinition.identifier)
            }
        }

        verifiedModelIdentifiers = updatedVerifiedModelIdentifiers
    }

    func selectModel(_ modelDefinition: WhisperModelDefinition) {
        selectedModelIdentifier = modelDefinition.identifier
        UserDefaults.standard.set(modelDefinition.identifier.rawValue, forKey: Self.selectedModelIdentifierKey)
    }

    func installSelectedModel() async {
        await installModel(selectedModelDefinition)
    }

    func installModel(_ modelDefinition: WhisperModelDefinition) async {
        guard !isDownloadingModel else {
            lastDownloadErrorMessage = WhisperModelManagerError.downloadInProgress.localizedDescription
            return
        }

        isDownloadingModel = true
        downloadingModelIdentifier = modelDefinition.identifier
        lastDownloadErrorMessage = nil

        do {
            try ensureModelsDirectoryExists()

            let downloadedFileURL = try await downloadModelFile(from: modelDefinition.downloadURL)

            guard await modelFile(at: downloadedFileURL, matches: modelDefinition) else {
                try? fileManager.removeItem(at: downloadedFileURL)
                throw WhisperModelManagerError.checksumMismatch
            }

            let finalModelURL = modelURL(for: modelDefinition)
            try? fileManager.removeItem(at: finalModelURL)
            try fileManager.moveItem(at: downloadedFileURL, to: finalModelURL)

            refreshInstalledModels()
            verifiedModelIdentifiers.insert(modelDefinition.identifier)
        } catch {
            lastDownloadErrorMessage = error.localizedDescription
        }

        isDownloadingModel = false
        downloadingModelIdentifier = nil
    }

    func removeModel(_ modelDefinition: WhisperModelDefinition) {
        for removableModelURL in removableModelURLs(for: modelDefinition) {
            try? fileManager.removeItem(at: removableModelURL)
        }

        installedModelIdentifiers.remove(modelDefinition.identifier)
        verifiedModelIdentifiers.remove(modelDefinition.identifier)
    }

    func installedModelURL(for modelDefinition: WhisperModelDefinition) -> URL? {
        for candidateModelURL in candidateModelURLs(for: modelDefinition) {
            if fileManager.fileExists(atPath: candidateModelURL.path) {
                return candidateModelURL
            }
        }

        return nil
    }

    func canRemoveModel(_ modelDefinition: WhisperModelDefinition) -> Bool {
        removableModelURLs(for: modelDefinition).contains { removableModelURL in
            fileManager.fileExists(atPath: removableModelURL.path)
        }
    }

    func startMonitoringModelFileChanges(onModelFilesChanged: @escaping @MainActor () -> Void) {
        stopMonitoringModelFileChanges()

        for modelDirectoryURL in modelDirectoryURLsToMonitor() {
            guard fileManager.fileExists(atPath: modelDirectoryURL.path) else { continue }

            let modelDirectoryFileDescriptor = open(modelDirectoryURL.path, O_EVTONLY)
            guard modelDirectoryFileDescriptor >= 0 else { continue }

            let modelDirectoryMonitorSource = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: modelDirectoryFileDescriptor,
                eventMask: [.write, .delete, .rename, .extend, .attrib],
                queue: .global(qos: .utility)
            )

            modelDirectoryMonitorSource.setEventHandler {
                Task { @MainActor in
                    onModelFilesChanged()
                }
            }

            modelDirectoryMonitorSource.setCancelHandler {
                close(modelDirectoryFileDescriptor)
            }

            modelDirectoryMonitorSource.resume()

            modelDirectoryMonitors.append(
                ModelDirectoryMonitor(
                    fileDescriptor: modelDirectoryFileDescriptor,
                    source: modelDirectoryMonitorSource
                )
            )
        }
    }

    func stopMonitoringModelFileChanges() {
        for modelDirectoryMonitor in modelDirectoryMonitors {
            modelDirectoryMonitor.source.cancel()
        }

        modelDirectoryMonitors.removeAll()
    }

    func requireSelectedModelURL() throws -> URL {
        guard isSelectedModelVerified, let selectedModelURL else {
            throw WhisperModelManagerError.selectedModelMissing
        }

        return selectedModelURL
    }

    private func downloadModelFile(from downloadURL: URL) async throws -> URL {
        let temporaryFileURL = temporaryDownloadURL(for: downloadURL)
        try? fileManager.removeItem(at: temporaryFileURL)

        let downloadedFileURL: URL
        let response: URLResponse

        (downloadedFileURL, response) = try await URLSession.shared.download(from: downloadURL)

        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        try fileManager.moveItem(at: downloadedFileURL, to: temporaryFileURL)
        return temporaryFileURL
    }

    private func modelFile(at modelURL: URL, matches modelDefinition: WhisperModelDefinition) async -> Bool {
        guard FileManager.default.fileExists(atPath: modelURL.path) else { return false }

        let modelVerificationCacheKey: ModelVerificationCacheKey

        do {
            modelVerificationCacheKey = try verificationCacheKey(
                for: modelURL,
                expectedHash: modelDefinition.expectedHash
            )
        } catch {
            return false
        }

        if let cachedVerificationResult = modelVerificationCache[modelVerificationCacheKey] {
            return cachedVerificationResult
        }

        let verificationResult = await Task.detached(priority: .utility) {
            do {
                return try Self.streamedHashString(
                    for: modelURL,
                    algorithm: modelDefinition.hashAlgorithm
                ) == modelDefinition.expectedHash
            } catch {
                return false
            }
        }.value

        modelVerificationCache[modelVerificationCacheKey] = verificationResult
        return verificationResult
    }

    private func verificationCacheKey(
        for modelURL: URL,
        expectedHash: String
    ) throws -> ModelVerificationCacheKey {
        let fileAttributes = try fileManager.attributesOfItem(atPath: modelURL.path)
        let fileSize = fileAttributes[.size] as? UInt64
            ?? (fileAttributes[.size] as? NSNumber)?.uint64Value
            ?? 0
        let modificationDate = fileAttributes[.modificationDate] as? Date ?? .distantPast

        return ModelVerificationCacheKey(
            path: modelURL.standardizedFileURL.path,
            fileSize: fileSize,
            modificationDate: modificationDate,
            expectedHash: expectedHash
        )
    }

    nonisolated private static func streamedHashString(
        for modelURL: URL,
        algorithm: WhisperModelHashAlgorithm
    ) throws -> String {
        switch algorithm {
        case .sha1:
            var hasher = Insecure.SHA1()
            try streamFile(at: modelURL) { fileChunkData in
                hasher.update(data: fileChunkData)
            }
            return hexString(for: hasher.finalize())
        case .sha256:
            var hasher = SHA256()
            try streamFile(at: modelURL) { fileChunkData in
                hasher.update(data: fileChunkData)
            }
            return hexString(for: hasher.finalize())
        }
    }

    nonisolated private static func streamFile(
        at fileURL: URL,
        updateHashWithFileChunkData: (Data) -> Void
    ) throws {
        guard let inputStream = InputStream(url: fileURL) else {
            throw CocoaError(.fileReadUnknown)
        }

        inputStream.open()
        defer { inputStream.close() }

        let bufferSize = 1024 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        while inputStream.hasBytesAvailable {
            let bytesRead = inputStream.read(buffer, maxLength: bufferSize)

            if bytesRead < 0 {
                throw inputStream.streamError ?? CocoaError(.fileReadUnknown)
            }

            if bytesRead == 0 {
                break
            }

            updateHashWithFileChunkData(Data(bytes: buffer, count: bytesRead))
        }
    }

    private func ensureModelsDirectoryExists() throws {
        try fileManager.createDirectory(
            at: modelsDirectoryURL,
            withIntermediateDirectories: true
        )
    }

    private func modelURL(for modelDefinition: WhisperModelDefinition) -> URL {
        modelsDirectoryURL.appendingPathComponent(modelDefinition.fileName)
    }

    private func candidateModelURLs(for modelDefinition: WhisperModelDefinition) -> [URL] {
        [
            modelURL(for: modelDefinition),
            bundledModelURL(for: modelDefinition)
        ].compactMap { $0 }
    }

    private func modelDirectoryURLsToMonitor() -> [URL] {
        [
            modelsDirectoryURL,
            bundledModelsDirectoryURL
        ].compactMap { $0 }
    }

    private func removableModelURLs(for modelDefinition: WhisperModelDefinition) -> [URL] {
        [modelURL(for: modelDefinition)]
    }

    private func bundledModelURL(for modelDefinition: WhisperModelDefinition) -> URL? {
        bundledModelsDirectoryURL?.appendingPathComponent(modelDefinition.fileName)
    }

    private func temporaryDownloadURL(for downloadURL: URL) -> URL {
        fileManager.temporaryDirectory
            .appendingPathComponent("clicky-\(downloadURL.lastPathComponent)-\(UUID().uuidString).download")
    }

    private func migrateLegacyModelsIfNeeded() {
        guard fileManager.fileExists(atPath: legacyModelsDirectoryURL.path) else { return }

        try? ensureModelsDirectoryExists()

        for modelDefinition in WhisperModelCatalog.allModels {
            let legacyModelURL = legacyModelsDirectoryURL.appendingPathComponent(modelDefinition.fileName)
            let whisperClickModelURL = modelURL(for: modelDefinition)

            guard fileManager.fileExists(atPath: legacyModelURL.path) else { continue }

            if fileManager.fileExists(atPath: whisperClickModelURL.path) {
                try? fileManager.removeItem(at: legacyModelURL)
            } else {
                try? fileManager.moveItem(at: legacyModelURL, to: whisperClickModelURL)
            }
        }
    }

    private var modelsDirectoryURL: URL {
        applicationSupportDirectoryURL
            .appendingPathComponent("Models", isDirectory: true)
    }

    private var applicationSupportDirectoryURL: URL {
        let applicationSupportURL = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory

        return applicationSupportURL
            .appendingPathComponent("WhisperClick", isDirectory: true)
    }

    private var legacyModelsDirectoryURL: URL {
        let applicationSupportURL = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory

        return applicationSupportURL
            .appendingPathComponent("Clicky", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    private var bundledModelsDirectoryURL: URL? {
        Bundle.main.resourceURL?
            .appendingPathComponent("Whisper", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    nonisolated private static func hexString<DigestType: Digest>(for digest: DigestType) -> String {
        digest.map { byte in
            String(format: "%02x", byte)
        }.joined()
    }
}
