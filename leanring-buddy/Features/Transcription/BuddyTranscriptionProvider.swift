//
//  BuddyTranscriptionProvider.swift
//  leanring-buddy
//
//  Local transcription boundary. Clicky records audio in the app shell, then
//  hands the completed file to Whisper through this small provider.
//

import Foundation

struct WhisperLanguageDefinition: Identifiable, Equatable {
    let code: String
    let displayName: String

    var id: String {
        code
    }
}

enum WhisperLanguageCatalog {
    static let automaticLanguageCode = "automatic"

    static let automaticLanguage = WhisperLanguageDefinition(
        code: automaticLanguageCode,
        displayName: "Automatic"
    )

    static let allLanguages: [WhisperLanguageDefinition] = [
        WhisperLanguageDefinition(code: "af", displayName: "Afrikaans"),
        WhisperLanguageDefinition(code: "sq", displayName: "Albanian"),
        WhisperLanguageDefinition(code: "am", displayName: "Amharic"),
        WhisperLanguageDefinition(code: "ar", displayName: "Arabic"),
        WhisperLanguageDefinition(code: "hy", displayName: "Armenian"),
        WhisperLanguageDefinition(code: "as", displayName: "Assamese"),
        WhisperLanguageDefinition(code: "az", displayName: "Azerbaijani"),
        WhisperLanguageDefinition(code: "ba", displayName: "Bashkir"),
        WhisperLanguageDefinition(code: "eu", displayName: "Basque"),
        WhisperLanguageDefinition(code: "be", displayName: "Belarusian"),
        WhisperLanguageDefinition(code: "bn", displayName: "Bengali"),
        WhisperLanguageDefinition(code: "bs", displayName: "Bosnian"),
        WhisperLanguageDefinition(code: "br", displayName: "Breton"),
        WhisperLanguageDefinition(code: "bg", displayName: "Bulgarian"),
        WhisperLanguageDefinition(code: "my", displayName: "Burmese"),
        WhisperLanguageDefinition(code: "ca", displayName: "Catalan"),
        WhisperLanguageDefinition(code: "zh", displayName: "Chinese"),
        WhisperLanguageDefinition(code: "hr", displayName: "Croatian"),
        WhisperLanguageDefinition(code: "cs", displayName: "Czech"),
        WhisperLanguageDefinition(code: "da", displayName: "Danish"),
        WhisperLanguageDefinition(code: "nl", displayName: "Dutch"),
        WhisperLanguageDefinition(code: "en", displayName: "English"),
        WhisperLanguageDefinition(code: "et", displayName: "Estonian"),
        WhisperLanguageDefinition(code: "fo", displayName: "Faroese"),
        WhisperLanguageDefinition(code: "fi", displayName: "Finnish"),
        WhisperLanguageDefinition(code: "fr", displayName: "French"),
        WhisperLanguageDefinition(code: "gl", displayName: "Galician"),
        WhisperLanguageDefinition(code: "ka", displayName: "Georgian"),
        WhisperLanguageDefinition(code: "de", displayName: "German"),
        WhisperLanguageDefinition(code: "el", displayName: "Greek"),
        WhisperLanguageDefinition(code: "gu", displayName: "Gujarati"),
        WhisperLanguageDefinition(code: "ht", displayName: "Haitian Creole"),
        WhisperLanguageDefinition(code: "ha", displayName: "Hausa"),
        WhisperLanguageDefinition(code: "haw", displayName: "Hawaiian"),
        WhisperLanguageDefinition(code: "he", displayName: "Hebrew"),
        WhisperLanguageDefinition(code: "hi", displayName: "Hindi"),
        WhisperLanguageDefinition(code: "hu", displayName: "Hungarian"),
        WhisperLanguageDefinition(code: "is", displayName: "Icelandic"),
        WhisperLanguageDefinition(code: "id", displayName: "Indonesian"),
        WhisperLanguageDefinition(code: "it", displayName: "Italian"),
        WhisperLanguageDefinition(code: "ja", displayName: "Japanese"),
        WhisperLanguageDefinition(code: "jw", displayName: "Javanese"),
        WhisperLanguageDefinition(code: "kn", displayName: "Kannada"),
        WhisperLanguageDefinition(code: "kk", displayName: "Kazakh"),
        WhisperLanguageDefinition(code: "km", displayName: "Khmer"),
        WhisperLanguageDefinition(code: "ko", displayName: "Korean"),
        WhisperLanguageDefinition(code: "lo", displayName: "Lao"),
        WhisperLanguageDefinition(code: "la", displayName: "Latin"),
        WhisperLanguageDefinition(code: "lv", displayName: "Latvian"),
        WhisperLanguageDefinition(code: "ln", displayName: "Lingala"),
        WhisperLanguageDefinition(code: "lt", displayName: "Lithuanian"),
        WhisperLanguageDefinition(code: "lb", displayName: "Luxembourgish"),
        WhisperLanguageDefinition(code: "mk", displayName: "Macedonian"),
        WhisperLanguageDefinition(code: "mg", displayName: "Malagasy"),
        WhisperLanguageDefinition(code: "ms", displayName: "Malay"),
        WhisperLanguageDefinition(code: "ml", displayName: "Malayalam"),
        WhisperLanguageDefinition(code: "mt", displayName: "Maltese"),
        WhisperLanguageDefinition(code: "mi", displayName: "Maori"),
        WhisperLanguageDefinition(code: "mr", displayName: "Marathi"),
        WhisperLanguageDefinition(code: "mn", displayName: "Mongolian"),
        WhisperLanguageDefinition(code: "ne", displayName: "Nepali"),
        WhisperLanguageDefinition(code: "no", displayName: "Norwegian"),
        WhisperLanguageDefinition(code: "nn", displayName: "Nynorsk"),
        WhisperLanguageDefinition(code: "oc", displayName: "Occitan"),
        WhisperLanguageDefinition(code: "ps", displayName: "Pashto"),
        WhisperLanguageDefinition(code: "fa", displayName: "Persian"),
        WhisperLanguageDefinition(code: "pl", displayName: "Polish"),
        WhisperLanguageDefinition(code: "pt", displayName: "Portuguese"),
        WhisperLanguageDefinition(code: "pa", displayName: "Punjabi"),
        WhisperLanguageDefinition(code: "ro", displayName: "Romanian"),
        WhisperLanguageDefinition(code: "ru", displayName: "Russian"),
        WhisperLanguageDefinition(code: "sa", displayName: "Sanskrit"),
        WhisperLanguageDefinition(code: "sr", displayName: "Serbian"),
        WhisperLanguageDefinition(code: "sn", displayName: "Shona"),
        WhisperLanguageDefinition(code: "sd", displayName: "Sindhi"),
        WhisperLanguageDefinition(code: "si", displayName: "Sinhala"),
        WhisperLanguageDefinition(code: "sk", displayName: "Slovak"),
        WhisperLanguageDefinition(code: "sl", displayName: "Slovenian"),
        WhisperLanguageDefinition(code: "so", displayName: "Somali"),
        WhisperLanguageDefinition(code: "es", displayName: "Spanish"),
        WhisperLanguageDefinition(code: "su", displayName: "Sundanese"),
        WhisperLanguageDefinition(code: "sw", displayName: "Swahili"),
        WhisperLanguageDefinition(code: "sv", displayName: "Swedish"),
        WhisperLanguageDefinition(code: "tl", displayName: "Tagalog"),
        WhisperLanguageDefinition(code: "tg", displayName: "Tajik"),
        WhisperLanguageDefinition(code: "ta", displayName: "Tamil"),
        WhisperLanguageDefinition(code: "tt", displayName: "Tatar"),
        WhisperLanguageDefinition(code: "te", displayName: "Telugu"),
        WhisperLanguageDefinition(code: "th", displayName: "Thai"),
        WhisperLanguageDefinition(code: "bo", displayName: "Tibetan"),
        WhisperLanguageDefinition(code: "tr", displayName: "Turkish"),
        WhisperLanguageDefinition(code: "tk", displayName: "Turkmen"),
        WhisperLanguageDefinition(code: "uk", displayName: "Ukrainian"),
        WhisperLanguageDefinition(code: "ur", displayName: "Urdu"),
        WhisperLanguageDefinition(code: "uz", displayName: "Uzbek"),
        WhisperLanguageDefinition(code: "vi", displayName: "Vietnamese"),
        WhisperLanguageDefinition(code: "cy", displayName: "Welsh"),
        WhisperLanguageDefinition(code: "yi", displayName: "Yiddish"),
        WhisperLanguageDefinition(code: "yo", displayName: "Yoruba")
    ]

    static func language(for code: String) -> WhisperLanguageDefinition? {
        if code == automaticLanguageCode {
            return automaticLanguage
        }

        return allLanguages.first { languageDefinition in
            languageDefinition.code == code
        }
    }
}

struct BuddyTranscriptionResult {
    let transcript: String
}

enum BuddyTranscriptionProviderError: LocalizedError {
    case outputFileMissing
    case emptyTranscript
    case processFailed(String)

    var errorDescription: String? {
        switch self {
        case .outputFileMissing:
            return "Whisper finished, but no transcript file was created."
        case .emptyTranscript:
            return "Whisper finished, but the transcript was empty."
        case .processFailed(let processOutput):
            return processOutput.isEmpty ? "Whisper failed to run." : processOutput
        }
    }
}

struct BuddyLocalWhisperTranscriptionProvider {
    static let displayName = "Local Whisper"

    private let outputDirectoryURL = FileManager.default.temporaryDirectory

    func transcribeAudio(
        at audioFileURL: URL,
        usingModelAt modelFileURL: URL,
        languageCode: String?
    ) async throws -> BuddyTranscriptionResult {
        let outputFileURL = makeOutputFileURL(for: audioFileURL)
        try? FileManager.default.removeItem(at: outputFileURL)

        _ = try await runWhisperProcess(
            for: audioFileURL,
            usingModelAt: modelFileURL,
            languageCode: languageCode
        )

        guard FileManager.default.fileExists(atPath: outputFileURL.path) else {
            throw BuddyTranscriptionProviderError.outputFileMissing
        }

        let transcript = try String(contentsOf: outputFileURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !transcript.isEmpty else {
            throw BuddyTranscriptionProviderError.emptyTranscript
        }

        return BuddyTranscriptionResult(transcript: transcript)
    }

    private func runWhisperProcess(
        for audioFileURL: URL,
        usingModelAt modelFileURL: URL,
        languageCode: String?
    ) async throws -> String {
        guard let whisperExecutableURL = WhisperRuntimeLocator.bundledWhisperExecutableURL() else {
            throw BuddyTranscriptionProviderError.processFailed("Bundled whisper-cli was not found.")
        }

        let processCancellationController = BuddyWhisperProcessCancellationController()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                let outputPipe = Pipe()
                let processOutputAccumulator = BuddyProcessOutputAccumulator()

                process.executableURL = whisperExecutableURL
                process.arguments = whisperArguments(
                    for: audioFileURL,
                    usingModelAt: modelFileURL,
                    languageCode: languageCode
                )
                process.standardOutput = outputPipe
                process.standardError = outputPipe

                processCancellationController.setProcess(process)

                let outputFileHandle = outputPipe.fileHandleForReading
                outputFileHandle.readabilityHandler = { readableFileHandle in
                    processOutputAccumulator.append(readableFileHandle.availableData)
                }

                process.terminationHandler = { finishedProcess in
                    outputFileHandle.readabilityHandler = nil
                    processOutputAccumulator.append(outputFileHandle.readDataToEndOfFile())

                    let processOutput = processOutputAccumulator.output

                    if finishedProcess.terminationStatus == 0 {
                        continuation.resume(returning: processOutput)
                        return
                    }

                    continuation.resume(
                        throwing: BuddyTranscriptionProviderError.processFailed(processOutput)
                    )
                }

                do {
                    try process.run()
                } catch {
                    outputFileHandle.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            processCancellationController.cancel()
        }
    }

    private func whisperArguments(
        for audioFileURL: URL,
        usingModelAt modelFileURL: URL,
        languageCode: String?
    ) -> [String] {
        let outputFileURL = makeOutputFileURL(for: audioFileURL)
        let outputFileBasePath = outputFileURL.deletingPathExtension().path

        var arguments = [
            "--model",
            modelFileURL.path,
            "--file",
            audioFileURL.path,
            "--output-txt",
            "--output-file",
            outputFileBasePath
        ]

        if let languageCode {
            arguments.append("--language")
            arguments.append(languageCode)
        }

        return arguments
    }

    private func makeOutputFileURL(for audioFileURL: URL) -> URL {
        outputDirectoryURL
            .appendingPathComponent(audioFileURL.deletingPathExtension().lastPathComponent)
            .appendingPathExtension("txt")
    }
}

private final class BuddyProcessOutputAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var outputData = Data()

    var output: String {
        lock.lock()
        defer { lock.unlock() }

        return String(data: outputData, encoding: .utf8) ?? ""
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }

        lock.lock()
        outputData.append(data)
        lock.unlock()
    }
}

private final class BuddyWhisperProcessCancellationController: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var isCancelled = false

    func setProcess(_ process: Process) {
        lock.lock()
        if isCancelled {
            lock.unlock()
            process.terminate()
            return
        }

        self.process = process
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let processToTerminate = process
        lock.unlock()

        processToTerminate?.terminate()
    }
}
