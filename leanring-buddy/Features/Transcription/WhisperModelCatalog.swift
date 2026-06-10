//
//  WhisperModelCatalog.swift
//  leanring-buddy
//
//  Supported local Whisper models that Clicky can download and manage.
//

import Foundation

enum WhisperModelIdentifier: String, CaseIterable, Codable {
    case base
    case small
    case largeV3TurboQ5
}

enum WhisperModelHashAlgorithm: String, Codable {
    case sha1
    case sha256
}

struct WhisperModelDefinition: Identifiable, Equatable {
    let identifier: WhisperModelIdentifier
    let displayName: String
    let shortDescription: String
    let fileName: String
    let downloadURL: URL
    let expectedHash: String
    let hashAlgorithm: WhisperModelHashAlgorithm
    let approximateDownloadSizeText: String
    let isRecommended: Bool

    var id: WhisperModelIdentifier {
        identifier
    }
}

enum WhisperModelCatalog {
    static let allModels: [WhisperModelDefinition] = [
        WhisperModelDefinition(
            identifier: .base,
            displayName: "Fast",
            shortDescription: "Small download, good for quick notes.",
            fileName: "ggml-base.bin",
            downloadURL: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin")!,
            expectedHash: "465707469ff3a37a2b9b8d8f89f2f99de7299dac",
            hashAlgorithm: .sha1,
            approximateDownloadSizeText: "142 MB",
            isRecommended: false
        ),
        WhisperModelDefinition(
            identifier: .small,
            displayName: "Balanced",
            shortDescription: "Recommended default for multilingual transcription.",
            fileName: "ggml-small.bin",
            downloadURL: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin")!,
            expectedHash: "55356645c2b361a969dfd0ef2c5a50d530afd8d5",
            hashAlgorithm: .sha1,
            approximateDownloadSizeText: "466 MB",
            isRecommended: true
        ),
        WhisperModelDefinition(
            identifier: .largeV3TurboQ5,
            displayName: "Accurate",
            shortDescription: "Stronger accuracy, larger download, best on Apple Silicon.",
            fileName: "ggml-large-v3-turbo-q5_0.bin",
            downloadURL: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin")!,
            expectedHash: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
            hashAlgorithm: .sha256,
            approximateDownloadSizeText: "547 MB",
            isRecommended: false
        )
    ]

    static let defaultModelIdentifier: WhisperModelIdentifier = .small

    static func modelDefinition(for identifier: WhisperModelIdentifier) -> WhisperModelDefinition {
        allModels.first { modelDefinition in
            modelDefinition.identifier == identifier
        } ?? allModels.first { modelDefinition in
            modelDefinition.identifier == defaultModelIdentifier
        }!
    }
}
