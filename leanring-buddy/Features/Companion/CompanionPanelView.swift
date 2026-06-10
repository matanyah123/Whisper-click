//
//  CompanionPanelView.swift
//  leanring-buddy
//
//  Minimal menu bar panel for the extracted Clicky shell.
//

import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

private enum PanelSectionStatus {
    case ready
    case attention
    case missing

    var iconName: String {
        switch self {
        case .ready:
            return "checkmark.circle.fill"
        case .attention:
            return "exclamationmark.circle.fill"
        case .missing:
            return "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .ready:
            return DS.Colors.success
        case .attention:
            return DS.Colors.warning
        case .missing:
            return DS.Colors.destructive
        }
    }
}

struct CompanionPanelView: View {
    private static let isSetupSectionExpandedKey = "clicky.isSetupSectionExpanded"
    private static let isModelSectionExpandedKey = "clicky.isModelSectionExpanded"

    @ObservedObject var companionManager: CompanionManager
    @State private var modelPendingDeletion: WhisperModelDefinition?
    @State private var isSetupSectionExpanded: Bool
    @State private var isModelSectionExpanded: Bool
    @State private var isShowingLanguageEditor = false
    @State private var languageSearchText = ""
    @State private var draggedTranscriptionLanguageCode: String?

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
        _isSetupSectionExpanded = State(
            initialValue: UserDefaults.standard.bool(forKey: Self.isSetupSectionExpandedKey)
        )
        _isModelSectionExpanded = State(
            initialValue: UserDefaults.standard.bool(forKey: Self.isModelSectionExpandedKey)
        )
    }

    var body: some View {
        Group {
            if isShowingLanguageEditor {
                languageEditorContent
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                mainPanelContent
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(width: 320)
        .background(panelBackground)
        .animation(.easeInOut(duration: 0.18), value: isShowingLanguageEditor)
        .onChange(of: isSetupSectionExpanded) { _, isExpanded in
            UserDefaults.standard.set(isExpanded, forKey: Self.isSetupSectionExpandedKey)
        }
        .onChange(of: isModelSectionExpanded) { _, isExpanded in
            UserDefaults.standard.set(isExpanded, forKey: Self.isModelSectionExpandedKey)
        }
        .confirmationDialog(
            modelDeletionConfirmationTitle,
            isPresented: isShowingModelDeletionConfirmation,
            titleVisibility: .visible,
            presenting: modelPendingDeletion
        ) { modelDefinition in
            Button("Delete Model", role: .destructive) {
                companionManager.removeWhisperModel(modelDefinition)
                modelPendingDeletion = nil
            }

            Button("Cancel", role: .cancel) {
                modelPendingDeletion = nil
            }
        } message: { modelDefinition in
            Text("This will permanently delete \(modelDefinition.displayName) from this Mac. You will need to download it again before you can use it.")
        }
    }

    private var mainPanelContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelHeader

            Divider()
                .background(DS.Colors.borderSubtle)
                .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 14) {
                Text(instructionText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                setupSection

                optionTilesSection
            }
            .padding(16)

            Divider()
                .background(DS.Colors.borderSubtle)
                .padding(.horizontal, 16)

            footerSection
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
    }

    private var instructionText: String {
        companionManager.isReadyForTranscription
            ? "Hold or press Control+Option to record. Release or press again to transcribe and copy automatically."
            : "Finish setup before recording. WhisperClick transcribes locally and copies the result to clipboard."
    }

    private var panelHeader: some View {
        HStack {
            Text("WhisperClick")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(DS.Colors.textPrimary)

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: statusDotColor.opacity(0.6), radius: 4)

                Text(statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DS.Colors.textTertiary)
            }

            Button(action: {
                NotificationCenter.default.post(name: .clickyDismissPanel, object: nil)
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(DS.Colors.textTertiary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .pointerCursor()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var setupSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Settings")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundColor(DS.Colors.textTertiary)

            collapsibleSectionHeader(
                title: "Setup",
                subtitle: setupSectionSubtitle,
                status: setupSectionStatus,
                isExpanded: $isSetupSectionExpanded
            )

            if isSetupSectionExpanded {
                setupDetailsSection
                    .padding(.horizontal)
            }

            Divider()
                .background(DS.Colors.borderSubtle)

            collapsibleSectionHeader(
                title: "Models",
                subtitle: modelSectionSubtitle,
                status: modelSectionStatus,
                isExpanded: $isModelSectionExpanded
            )

            if isModelSectionExpanded {
                modelPickerSection
                    .padding(.horizontal)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: DS.CornerRadius.medium, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.CornerRadius.medium, style: .continuous)
                .stroke(DS.Colors.borderSubtle, lineWidth: 0.5)
        )
    }
    
    

    private func collapsibleSectionHeader(
        title: String,
        subtitle: String,
        status: PanelSectionStatus,
        isExpanded: Binding<Bool>
    ) -> some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.18)) {
                isExpanded.wrappedValue.toggle()
            }
        }) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: status.iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(status.color)
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textSecondary)

                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(DS.Colors.textTertiary)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .pointerCursor()
    }

    private func setupActionRow(
        iconName: String,
        title: String,
        detail: String,
        status: PanelSectionStatus,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(status.color)
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textSecondary)

                    Text(detail)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: status.iconName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(status.color)
                    .frame(width: 14, height: 14)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .pointerCursor()
    }

    private var setupDetailsSection: some View {
        VStack(spacing: 6) {
            Divider()

            setupActionRow(
                iconName: "mic",
                title: "Microphone",
                detail: companionManager.hasMicrophonePermission
                    ? "Allowed to capture push-to-talk audio"
                    : "Required to record your voice locally",
                status: companionManager.hasMicrophonePermission ? .ready : .missing,
                action: companionManager.openMicrophoneSettings
            )

            setupActionRow(
                iconName: "keyboard",
                title: "Keyboard shortcut",
                detail: companionManager.hasAccessibilityPermission
                    ? "Allowed to listen for Control+Option"
                    : "Accessibility permission is required",
                status: companionManager.hasAccessibilityPermission ? .ready : .missing,
                action: companionManager.openAccessibilitySettings
            )

            setupActionRow(
                iconName: "waveform",
                title: "Transcription model",
                detail: modelSectionSubtitle,
                status: modelSectionStatus,
                action: {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isModelSectionExpanded = true
                    }
                }
            )
        }
    }

    private var setupSectionStatus: PanelSectionStatus {
        guard companionManager.hasMicrophonePermission,
              companionManager.hasAccessibilityPermission else {
            return .missing
        }

        return modelSectionStatus
    }

    private var setupSectionSubtitle: String {
        if !companionManager.hasMicrophonePermission || !companionManager.hasAccessibilityPermission {
            return "Permissions need attention"
        }

        switch modelSectionStatus {
        case .ready:
            return "Ready to record and transcribe"
        case .attention:
            return "Select or verify a downloaded model"
        case .missing:
            return "Install a transcription model"
        }
    }

    private var modelSectionStatus: PanelSectionStatus {
        if companionManager.whisperModelManager.isSelectedModelVerified {
            return .ready
        }

        if !companionManager.whisperModelManager.installedModelIdentifiers.isEmpty {
            return .attention
        }

        return .missing
    }

    private var modelSectionSubtitle: String {
        switch modelSectionStatus {
        case .ready:
            return "\(companionManager.whisperModelManager.selectedModelDefinition.displayName) is active"
        case .attention:
            return "A model is installed, but the selected model is not ready"
        case .missing:
            return "Download a local Whisper model"
        }
    }

    private var modelPickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            ForEach(WhisperModelCatalog.allModels) { modelDefinition in
                modelOptionButton(modelDefinition)
            }

            Button(action: {
                companionManager.installSelectedWhisperModel()
            }) {
                HStack(spacing: 6) {
                    Image(systemName: companionManager.whisperModelManager.isDownloadingModel ? "arrow.down.circle" : "square.and.arrow.down")
                        .font(.system(size: 11, weight: .semibold))

                    Text(modelInstallButtonText)
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .foregroundColor(DS.Colors.textOnAccent)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: DS.CornerRadius.small, style: .continuous)
                        .fill(DS.Colors.accent)
                )
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .disabled(
                companionManager.whisperModelManager.isDownloadingModel
                    || companionManager.whisperModelManager.isSelectedModelVerified
            )
            .opacity(companionManager.whisperModelManager.isSelectedModelVerified ? 0.55 : 1)

            if let lastDownloadErrorMessage = companionManager.whisperModelManager.lastDownloadErrorMessage {
                Text(lastDownloadErrorMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(DS.Colors.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func modelOptionButton(_ modelDefinition: WhisperModelDefinition) -> some View {
        let isSelected = companionManager.whisperModelManager.selectedModelIdentifier == modelDefinition.identifier
        let isVerified = companionManager.whisperModelManager.verifiedModelIdentifiers.contains(modelDefinition.identifier)
        let isInstalled = companionManager.whisperModelManager.installedModelIdentifiers.contains(modelDefinition.identifier)
        let canRemoveModel = companionManager.whisperModelManager.canRemoveModel(modelDefinition)

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: modelSelectionIconName(isSelected: isSelected))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(modelSelectionIconColor(isSelected: isSelected))
                .frame(width: 14, height: 14)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(modelDefinition.displayName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textSecondary)

                    if modelDefinition.isRecommended {
                        Text("Recommended")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(DS.Colors.success)
                    }
                }

                Text(modelStatusText(for: modelDefinition, isSelected: isSelected, isVerified: isVerified))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(isVerified ? DS.Colors.success : DS.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if isInstalled {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(DS.Colors.success)
                    .frame(width: 14, height: 14)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            companionManager.selectWhisperModel(modelDefinition)
        }
        .pointerCursor()
        .contextMenu {
            if isInstalled {
                Button("Show in Finder") {
                    companionManager.revealWhisperModelInFinder(modelDefinition)
                }
            }

            if canRemoveModel {
                Button("Delete Model", role: .destructive) {
                    modelPendingDeletion = modelDefinition
                }
            }
        }
    }

    private var isShowingModelDeletionConfirmation: Binding<Bool> {
        Binding(
            get: {
                modelPendingDeletion != nil
            },
            set: { isShowingConfirmation in
                if !isShowingConfirmation {
                    modelPendingDeletion = nil
                }
            }
        )
    }

    private var modelDeletionConfirmationTitle: String {
        guard let modelPendingDeletion else {
            return "Delete model?"
        }

        return "Delete \(modelPendingDeletion.displayName)?"
    }

    private var modelInstallButtonText: String {
        if companionManager.whisperModelManager.isDownloadingModel {
            return "Installing \(companionManager.whisperModelManager.selectedModelDefinition.displayName)..."
        }

        if companionManager.whisperModelManager.isSelectedModelVerified {
            return "\(companionManager.whisperModelManager.selectedModelDefinition.displayName) Installed"
        }

        return "Install \(companionManager.whisperModelManager.selectedModelDefinition.displayName)"
    }

    private func modelSelectionIconName(isSelected: Bool) -> String {
        if isSelected {
            return "largecircle.fill.circle"
        }

        return "circle"
    }

    private func modelSelectionIconColor(isSelected: Bool) -> Color {
        if isSelected {
            return DS.Colors.accent
        }

        return DS.Colors.textTertiary
    }

    private func modelStatusText(
        for modelDefinition: WhisperModelDefinition,
        isSelected: Bool,
        isVerified: Bool
    ) -> String {
        if isSelected && isVerified {
            return "Installed and active"
        }

        if isVerified {
            return "Installed"
        }

        return "\(modelDefinition.shortDescription) \(modelDefinition.approximateDownloadSizeText)"
    }

    private var optionTilesSection: some View {
        HStack(spacing: 10) {
            pasteSection
            languageSection
        }
    }

    private var pasteSection: some View {
        Button(action: {
            companionManager.toggleAutoPastePreference()
        }) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: companionManager.shouldAutoPaste ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(
                        companionManager.shouldAutoPaste
                            ? DS.Colors.accent
                            : DS.Colors.textTertiary
                    )
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto paste")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textSecondary)

                    Text("Paste automatically after every transcription")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
            .padding(10)
            .optionTileChrome()
        }
        .buttonStyle(.plain)
        .pointerCursor()
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(DS.Colors.accent)
                    .frame(width: 18)

                Spacer(minLength: 0)

                Button(action: {
                    isShowingLanguageEditor = true
                }) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .pointerCursor()
            }

            HStack{
                VStack(alignment: .leading, spacing: 2) {
                    Text("Language")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textSecondary)
                    
                    Text(selectedLanguageDisplayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                    
                    Text("Switch with control+option+tab.")
                        .font(.system(size: 9, weight: .light))
                        .foregroundColor(DS.Colors.textTertiary)
                }
                
                Spacer()
                
                Menu {
                    ForEach(companionManager.configuredTranscriptionLanguages) { languageDefinition in
                        Button(action: {
                            companionManager.selectTranscriptionLanguage(languageDefinition)
                        }) {
                            Label(
                                languageDefinition.displayName,
                                systemImage: companionManager.selectedTranscriptionLanguageCode == languageDefinition.code
                                    ? "checkmark"
                                    : ""
                            )
                        }
                    }

                    Divider()

                    Button(action: {
                        isShowingLanguageEditor = true
                    }) {
                        Label("Add Language", systemImage: "plus")
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 18, height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

            }
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
        .padding(10)
        .optionTileChrome()
    }

    private var selectedLanguageDisplayName: String {
        companionManager.selectedTranscriptionLanguage?.displayName
            ?? WhisperLanguageCatalog.automaticLanguage.displayName
    }

    private var languageEditorContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(action: {
                    isShowingLanguageEditor = false
                    languageSearchText = ""
                    draggedTranscriptionLanguageCode = nil
                }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .pointerCursor()

                Text("Languages")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(DS.Colors.textPrimary)

                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Selected")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(DS.Colors.textTertiary)

                configuredLanguageRow(WhisperLanguageCatalog.automaticLanguage)

                ForEach(companionManager.addedTranscriptionLanguages) { languageDefinition in
                    configuredLanguageRow(languageDefinition)
                        .contentShape(Rectangle())
                        .onDrag {
                            draggedTranscriptionLanguageCode = languageDefinition.code
                            return NSItemProvider(object: languageDefinition.code as NSString)
                        }
                        .onDrop(of: [UTType.plainText], isTargeted: nil) { _ in
                            guard let draggedTranscriptionLanguageCode,
                                  draggedTranscriptionLanguageCode != languageDefinition.code
                            else {
                                return false
                            }

                            companionManager.moveTranscriptionLanguage(
                                withCode: draggedTranscriptionLanguageCode,
                                toTargetCode: languageDefinition.code
                            )
                            self.draggedTranscriptionLanguageCode = nil
                            return true
                        }
                }
            }

            Divider()
                .background(DS.Colors.borderSubtle)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)

                    TextField("Search languages", text: $languageSearchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DS.Colors.textPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: DS.CornerRadius.small, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.CornerRadius.small, style: .continuous)
                        .stroke(DS.Colors.borderSubtle, lineWidth: 0.5)
                )

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredLanguagesForAdding) { languageDefinition in
                            Button(action: {
                                companionManager.addTranscriptionLanguage(languageDefinition)
                                languageSearchText = ""
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(DS.Colors.accent)
                                        .frame(width: 16)

                                    Text(languageDefinition.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(DS.Colors.textSecondary)

                                    Spacer()
                                }
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .pointerCursor()
                        }
                    }
                }
                .frame(height: 160)
            }
        }
        .padding(16)
    }

    private func configuredLanguageRow(_ languageDefinition: WhisperLanguageDefinition) -> some View {
        let isAutomatic = languageDefinition.code == WhisperLanguageCatalog.automaticLanguageCode
        let isSelected = companionManager.selectedTranscriptionLanguageCode == languageDefinition.code

        return HStack(spacing: 8) {
            Button(action: {
                companionManager.selectTranscriptionLanguage(languageDefinition)
            }) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(isSelected ? DS.Colors.accent : DS.Colors.textTertiary)
                    .frame(width: 16)
            }
            .buttonStyle(.plain)
            .pointerCursor()

            Text(languageDefinition.displayName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(DS.Colors.textSecondary)

            Spacer()

            if !isAutomatic {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(DS.Colors.textTertiary)
                    .frame(width: 18, height: 18)
                    .help("Drag to reorder")
                    .pointerCursor()

                Button(action: {
                    companionManager.removeTranscriptionLanguage(languageDefinition)
                }) {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(DS.Colors.destructive)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .pointerCursor()
            }
        }
        .padding(.vertical, 5)
    }

    private var filteredLanguagesForAdding: [WhisperLanguageDefinition] {
        let configuredLanguageCodes = Set(companionManager.configuredTranscriptionLanguages.map(\.code))
        let availableLanguages = WhisperLanguageCatalog.allLanguages.filter { languageDefinition in
            !configuredLanguageCodes.contains(languageDefinition.code)
        }

        guard !languageSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return availableLanguages
        }

        return availableLanguages.filter { languageDefinition in
            languageDefinition.displayName.localizedCaseInsensitiveContains(languageSearchText)
                || languageDefinition.code.localizedCaseInsensitiveContains(languageSearchText)
        }
    }

    private var footerSection: some View {
        HStack {
            Spacer()

            Button(action: {
                NSApp.terminate(nil)
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "power")
                        .font(.system(size: 11, weight: .medium))
                    Text("Quit")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(DS.Colors.textTertiary)
            }
            .buttonStyle(.plain)
            .pointerCursor()
        }
    }

    private var panelBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(DS.Colors.background)
            .shadow(color: Color.black.opacity(0.5), radius: 20, x: 0, y: 10)
            .shadow(color: Color.black.opacity(0.3), radius: 4, x: 0, y: 2)
    }

    private var statusDotColor: Color {
        if !companionManager.isReadyForTranscription {
            return setupSectionStatus.color
        }

        switch companionManager.voiceState {
        case .idle:
            return DS.Colors.success
        case .preparingToRecord, .listening, .transcribing:
            return DS.Colors.blue400
        case .copiedToClipboard:
            return DS.Colors.success
        case .failed:
            return DS.Colors.warning
        }
    }

    private var statusText: String {
        if !companionManager.isReadyForTranscription {
            return "Setup"
        }

        switch companionManager.voiceState {
        case .idle:
            return "Ready"
        case .preparingToRecord:
            return "Preparing"
        case .listening:
            return "Recording"
        case .transcribing:
            return "Transcribing"
        case .copiedToClipboard:
            return "Copied"
        case .failed:
            return "Failed"
        }
    }
}

private extension View {
    func optionTileChrome() -> some View {
        background(
            RoundedRectangle(cornerRadius: DS.CornerRadius.medium, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.CornerRadius.medium, style: .continuous)
                .stroke(DS.Colors.borderSubtle, lineWidth: 0.5)
        )
    }
}
