//
//  DirectRAWSettingsView.swift
//  AISmartFramingCamera
//
//  Clean Flat Dark Native Direct RAW Config & Libpatcher Tuning View.
//  Follows clean-ui-form-craft: #000000 canvas, #141416 grouped surfaces, 0.5pt neutral dividers,
//  neutral monochrome icons, zero colored borders, two-tier Cơ bản / Chuyên sâu disclosure,
//  instant live-apply editing, real-time C++20 Tone Curve preview, and collapsible last-shot diagnostics.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Monoline 1.5pt Bayer Sensor Grid Icon (Align Settings Style)

public struct AlignDirectRAWIcon: View {
    public let color: Color

    public init(color: Color) {
        self.color = color
    }

    public var body: some View {
        Canvas { ctx, size in
            let pad: CGFloat = 2.4
            let rect = CGRect(x: pad, y: pad, width: size.width - pad * 2, height: size.height - pad * 2)
            let outer = Path(roundedRect: rect, cornerRadius: 3.4)
            ctx.stroke(outer, with: .color(color), lineWidth: 1.45)

            // 2x2 Bayer CFA grid inside sensor frame
            var cross = Path()
            cross.move(to: CGPoint(x: rect.midX, y: rect.minY))
            cross.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            cross.move(to: CGPoint(x: rect.minX, y: rect.midY))
            cross.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            ctx.stroke(cross, with: .color(color.opacity(0.75)), lineWidth: 1.1)

            // Corner pixel dots denoting raw sensor mosaic
            let dotR: CGFloat = 1.15
            let pts: [CGPoint] = [
                CGPoint(x: rect.minX + rect.width * 0.25, y: rect.minY + rect.height * 0.25),
                CGPoint(x: rect.minX + rect.width * 0.75, y: rect.minY + rect.height * 0.75)
            ]
            for p in pts {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(color))
            }
        }
    }
}

// MARK: - Live Monochrome Tone Curve Preview (C++20 Fritsch-Carlson Cubic Hermite LUT)

private struct DirectRAWToneCurveGraph: View {
    let tone: DirectRAWToneConfig

    var body: some View {
        let lut = NativeBayerRawBridge.buildToneCurveLUT256(tone: tone)
        Canvas { ctx, size in
            let pad: CGFloat = 10
            let w = max(1, size.width - pad * 2)
            let h = max(1, size.height - pad * 2)
            let rect = CGRect(x: pad, y: pad, width: w, height: h)

            // Subtle 4x4 neutral hairline grid
            var grid = Path()
            for i in 0...4 {
                let f = CGFloat(i) / 4.0
                let x = rect.minX + w * f
                let y = rect.minY + h * f
                grid.move(to: CGPoint(x: x, y: rect.minY))
                grid.addLine(to: CGPoint(x: x, y: rect.maxY))
                grid.move(to: CGPoint(x: rect.minX, y: y))
                grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            ctx.stroke(grid, with: .color(Color.white.opacity(0.08)), lineWidth: 0.6)

            // Linear identity diagonal reference
            var diag = Path()
            diag.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            diag.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            ctx.stroke(
                diag,
                with: .color(Color.white.opacity(0.18)),
                style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])
            )

            // Monotonic Hermite curve evaluated directly by C++20 `nbr_build_tone_curve_lut256`
            guard lut.count == 256 else { return }
            var curve = Path()
            for idx in stride(from: 0, through: 255, by: 2) {
                let x = rect.minX + (CGFloat(idx) / 255.0) * w
                let y = rect.maxY - CGFloat(max(0, min(1, lut[idx]))) * h
                if idx == 0 {
                    curve.move(to: CGPoint(x: x, y: y))
                } else {
                    curve.addLine(to: CGPoint(x: x, y: y))
                }
            }
            let lastY = rect.maxY - CGFloat(max(0, min(1, lut[255]))) * h
            curve.addLine(to: CGPoint(x: rect.maxX, y: lastY))
            ctx.stroke(curve, with: .color(Color.white.opacity(0.92)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))

            // 5 control knot markers along the real curve
            let knotXs: [Double] = [0.15, 0.32, 0.50, 0.72, 0.90]
            for kx in knotXs {
                let idx = max(0, min(255, Int((kx * 255.0).rounded())))
                let px = rect.minX + CGFloat(kx) * w
                let py = rect.maxY - CGFloat(max(0, min(1, lut[idx]))) * h
                let dot = CGRect(x: px - 2.6, y: py - 2.6, width: 5.2, height: 5.2)
                ctx.fill(Path(ellipseIn: dot), with: .color(.white))
            }
        }
        .frame(height: 118)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.55))
        )
    }
}

// MARK: - Direct RAW Config & Deep Tuning View

public struct DirectRAWSettingsView: View {
    @ObservedObject var viewModel: CameraViewModel
    @ObservedObject private var store = DirectRAWConfigStore.shared
    @ObservedObject private var diagnosticsStore = DirectRAWDiagnosticsStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var draftConfig: DirectRAWConfig = DirectRAWConfigStore.shared.activeConfig
    @State private var tuningTier: TuningTier = .basic
    @State private var expandedSection: AdvancedSection? = .denoise
    @State private var isDiagnosticsExpanded: Bool = false

    @State private var isImportingXML: Bool = false
    @State private var isImportingLUT: Bool = false
    @State private var isShowingSaveAsAlert: Bool = false
    @State private var saveAsNameInput: String = ""
    @State private var renamingConfigID: String? = nil
    @State private var renameNameInput: String = ""
    @State private var exportedXMLURL: URL? = nil
    @State private var toastMessage: String? = nil

    private let canvasColor = Color.black
    private let cardSurface = Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 22.0 / 255.0) // #141416
    private let dividerColor = Color.white.opacity(0.08)
    private let frameOptions: [Int] = [4, 6, 8, 12, 16]

    private enum TuningTier: String, CaseIterable, Identifiable {
        case basic = "Basic"
        case advanced = "Advanced"
        var id: String { rawValue }
    }

    private enum AdvancedSection: String, CaseIterable, Identifiable {
        case capture = "RAW Capture & Exposure"
        case merge   = "DFT Merge & Anti-Ghost"
        case denoise = "Luma / Chroma Denoise"
        case sharpen = "Multi-Band Sharpen & Halo Clamp"
        case toneColor = "Tone, Curves & Color"
        var id: String { rawValue }
    }

    public init(viewModel: CameraViewModel) {
        self.viewModel = viewModel
    }

    private var hardwareStatusLabel: String {
        switch viewModel.directRAWSessionStatus {
        case .activePureBayer(let lensName, let bayerFormat):
            return "\(lensName) · Bayer \(bayerFormat) thuần"
        case .fallbackStandard(let reason):
            return reason
        case .inactive:
            return "Ready for pure Bayer RAW capture"
        }
    }

    private var cubeFileType: UTType {
        UTType(filenameExtension: "cube") ?? .plainText
    }

    public var body: some View {
        ZStack {
            canvasColor.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                Rectangle()
                    .fill(dividerColor)
                    .frame(height: 0.5)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        hardwareStatusCaption
                        configLibrarySection
                        tierSegmentedControl

                        if tuningTier == .basic {
                            basicTuningSections
                        } else {
                            advancedTuningSections
                        }

                        lastShotDiagnosticsSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 40)
                }
            }

            if let msg = toastMessage {
                VStack {
                    Spacer()
                    ToastBanner(message: msg)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            store.reloadFromDisk()
            loadConfigIntoDraft(store.activeConfig)
        }
        .onChangeCompatible(of: toastMessage) { newMsg in
            guard let newMsg, !newMsg.isEmpty else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_100_000_000)
                withAnimation(.easeInOut(duration: 0.20)) {
                    if toastMessage == newMsg { toastMessage = nil }
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingXML,
            allowedContentTypes: [.xml],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let imported = try store.importXMLFile(from: url)
                    loadConfigIntoDraft(imported)
                    toastMessage = "Imported \(imported.name)"
                } catch {
                    toastMessage = error.localizedDescription
                }
            case .failure(let error):
                toastMessage = "Could not open XML: \(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $isImportingLUT,
            allowedContentTypes: [cubeFileType, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let name = try store.importCubeLUTFile(from: url)
                    draftConfig.color.lutFileName = name
                    if draftConfig.color.lutIntensity < 0.05 {
                        draftConfig.color.lutIntensity = 0.75
                    }
                    commitLiveEdit()
                    toastMessage = "Imported LUT: \(name)"
                } catch {
                    toastMessage = "Lỗi nhập LUT: \(error.localizedDescription)"
                }
            case .failure(let error):
                toastMessage = "Could not open LUT: \(error.localizedDescription)"
            }
        }
        .alert("Save Custom Profile", isPresented: $isShowingSaveAsAlert) {
            TextField("Profile name", text: $saveAsNameInput)
            Button("Save") {
                var toSave = draftConfig
                let trimmed = saveAsNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { toSave.name = trimmed }
                toSave.isBuiltIn = false
                if toSave.id.hasPrefix("builtin.") {
                    toSave.id = "custom.\(UUID().uuidString.lowercased())"
                }
                let saved = store.saveEditedConfig(toSave)
                loadConfigIntoDraft(saved)
                toastMessage = "Saved \(saved.name)"
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved as an .xml file for automatic recall and sharing.")
        }
        .alert("Rename Profile", isPresented: Binding(
            get: { renamingConfigID != nil },
            set: { if !$0 { renamingConfigID = nil } }
        )) {
            TextField("New name", text: $renameNameInput)
            Button("Save") {
                if let id = renamingConfigID,
                   let renamed = store.renameCustomConfig(id: id, newName: renameNameInput) {
                    if store.activeConfigID == renamed.id {
                        loadConfigIntoDraft(renamed)
                    }
                    toastMessage = "Renamed to \(renamed.name)"
                }
                renamingConfigID = nil
            }
            Button("Cancel", role: .cancel) { renamingConfigID = nil }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        ZStack {
            Text("Direct RAW Config")
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundColor(.white)

            HStack(spacing: 8) {
                AlignCircularBackButton {
                    dismiss()
                }

                Spacer()

                if let shareURL = exportedXMLURL {
                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white.opacity(0.88))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.09)))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Xuất file XML")
                }

                Menu {
                    Button {
                        isImportingXML = true
                    } label: {
                        Label("Nhập file XML", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        saveAsNameInput = "\(draftConfig.name) (Custom)"
                        isShowingSaveAsAlert = true
                    } label: {
                        Label("Save as New", systemImage: "doc.badge.plus")
                    }

                    if store.hasUnsavedBuiltInTweaks {
                        Button {
                            store.discardLiveBuiltInDraft()
                            loadConfigIntoDraft(store.activeConfig)
                            toastMessage = "Restored default preset"
                        } label: {
                            Label("Reset Preset", systemImage: "arrow.uturn.backward")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white.opacity(0.09)))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("XML profile options")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var hardwareStatusCaption: some View {
        HStack(spacing: 8) {
            AlignDirectRAWIcon(color: .white.opacity(0.58))
                .frame(width: 15, height: 15)
            Text(hardwareStatusLabel)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundColor(.white.opacity(0.56))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Section 1: XML Preset & Custom Config Library

    private var configLibrarySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("XML Profiles")
                Spacer()
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    isImportingXML = true
                } label: {
                    Text("Nhập XML")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.72))
                        .padding(.horizontal, 8)
                        .frame(minHeight: 32)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                let configs = store.allConfigs
                ForEach(Array(configs.enumerated()), id: \.element.id) { index, cfg in
                    let isSelected = (store.activeConfigID == cfg.id)
                    HStack(spacing: 10) {
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            store.selectConfig(id: cfg.id)
                            loadConfigIntoDraft(store.activeConfig)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                                    .opacity(isSelected ? 1.0 : 0.0)
                                    .frame(width: 16)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cfg.name)
                                        .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                                        .foregroundColor(isSelected ? .white : .white.opacity(0.84))
                                        .lineLimit(1)

                                    if !cfg.notes.isEmpty {
                                        Text(cfg.notes)
                                            .font(.system(size: 12, weight: .regular))
                                            .foregroundColor(.white.opacity(0.45))
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 6)
                            }
                            .frame(minHeight: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if !cfg.isBuiltIn {
                            Menu {
                                Button {
                                    let copy = store.duplicateConfig(cfg)
                                    loadConfigIntoDraft(copy)
                                    toastMessage = "Duplicated \(copy.name)"
                                } label: {
                                    Label("Duplicate", systemImage: "plus.square.on.square")
                                }

                                Button {
                                    renameNameInput = cfg.name
                                    renamingConfigID = cfg.id
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }

                                Button(role: .destructive) {
                                    store.deleteCustomConfig(id: cfg.id)
                                    loadConfigIntoDraft(store.activeConfig)
                                    toastMessage = "Deleted \(cfg.name)"
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white.opacity(0.46))
                                    .frame(width: 36, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Options for \(cfg.name)")
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, cfg.isBuiltIn ? 14 : 6)

                    if index < configs.count - 1 {
                        cardHairline(leading: 42)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardSurface)
            )

            // Quiet inline notice when tweaking an immutable built-in preset (changes ALREADY apply live on next shot!)
            if store.hasUnsavedBuiltInTweaks {
                HStack(spacing: 10) {
                    Text("Unsaved changes active")
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button("Undo") {
                        UISelectionFeedbackGenerator().selectionChanged()
                        store.discardLiveBuiltInDraft()
                        loadConfigIntoDraft(store.activeConfig)
                        toastMessage = "Restored preset"
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.62))
                    .frame(minHeight: 34)
                    .buttonStyle(.plain)

                    Button("Save Copy") {
                        UISelectionFeedbackGenerator().selectionChanged()
                        saveAsNameInput = "\(draftConfig.name) (Edited)"
                        isShowingSaveAsAlert = true
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.white))
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(cardSurface)
                )
            }
        }
    }

    // MARK: - Segmented Control (Cơ bản | Chuyên sâu)

    private var tierSegmentedControl: some View {
        HStack(spacing: 4) {
            ForEach(TuningTier.allCases) { tier in
                let active = (tuningTier == tier)
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        tuningTier = tier
                    }
                } label: {
                    Text(tier.rawValue)
                        .font(.system(size: 14, weight: active ? .semibold : .medium))
                        .foregroundColor(active ? .black : .white.opacity(0.68))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(active ? Color.white : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardSurface)
        )
    }

    // MARK: - Tier 1: Cơ bản (6 Clean, Photographer-Friendly Controls)

    private var basicTuningSections: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Card 1: Thu & Gộp ảnh
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Capture & Merge")
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Merged Frames")
                                .font(.system(size: 14.5))
                                .foregroundColor(.white.opacity(0.90))
                            Spacer()
                            Text("\(draftConfig.capture.frameCount) khung")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.62))
                        }

                        HStack(spacing: 6) {
                            ForEach(frameOptions, id: \.self) { count in
                                let picked = (draftConfig.capture.frameCount == count)
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    draftConfig.capture.frameCount = count
                                    commitLiveEdit()
                                } label: {
                                    Text("\(count)")
                                        .font(.system(size: 13.5, weight: picked ? .semibold : .medium))
                                        .foregroundColor(picked ? .black : .white.opacity(0.76))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .fill(picked ? Color.white : Color.white.opacity(0.08))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text("Fewer frames shoot faster; more frames reduce low-light noise.")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.42))
                    }
                    .padding(14)

                    cardHairline(leading: 14)

                    sliderRow(
                        title: "Highlight Protection (EV)",
                        hint: "Slightly lower EV prevents blown skies or bright lights",
                        value: bindingFloat(\.capture.exposureBiasEV),
                        range: -2.0...0.5,
                        step: 0.05,
                        format: "%+.2f EV"
                    )
                    .padding(14)

                    cardHairline(leading: 14)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Also Save 16-bit Linear DNG")
                                .font(.system(size: 14.5))
                                .foregroundColor(.white.opacity(0.90))
                            Text("Save merged raw file to the app's RAW folder")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.42))
                        }
                        Spacer(minLength: 8)
                        Toggle("", isOn: Binding(
                            get: { draftConfig.capture.saveMergedLinearDNG },
                            set: { v in draftConfig.capture.saveMergedLinearDNG = v; commitLiveEdit() }
                        ))
                        .labelsHidden()
                        .toggleStyle(AlignCleanToggleStyle())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardSurface))
            }

            // Card 2: Độ nét & Khử nhiễu
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Sharpness & Denoise")
                VStack(alignment: .leading, spacing: 0) {
                    sliderRow(
                        title: "Sharpness",
                        hint: "Balances fine detail and micro-contrast with halo limiting",
                        value: unifiedSharpnessBinding,
                        range: 0.0...1.6,
                        step: 0.02,
                        format: "%.2f"
                    )
                    .padding(14)

                    cardHairline(leading: 14)

                    sliderRow(
                        title: "Chroma Denoise",
                        hint: "Removes color blotches without smearing detail",
                        value: bindingFloat(\.denoise.chromaDenoiseStrength),
                        range: 0.0...1.5,
                        step: 0.02,
                        format: "%.2f"
                    )
                    .padding(14)

                    cardHairline(leading: 14)

                    sliderRow(
                        title: "Luma Denoise",
                        hint: "Keep low for natural camera-like grain",
                        value: bindingFloat(\.denoise.lumaDenoiseStrength),
                        range: 0.0...1.0,
                        step: 0.02,
                        format: "%.2f"
                    )
                    .padding(14)
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardSurface))
            }

            // Card 3: Ánh sáng & Màu sắc
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Tone & Color")
                VStack(alignment: .leading, spacing: 0) {
                    sliderRow(
                        title: "Local HDR (Shadows & Highlights)",
                        hint: "Lifts shadow detail without flattening contrast",
                        value: unifiedHDRBinding,
                        range: 0.0...1.4,
                        step: 0.02,
                        format: "%.2f"
                    )
                    .padding(14)

                    cardHairline(leading: 14)

                    sliderRow(
                        title: "Color Richness",
                        hint: nil,
                        value: bindingFloat(\.color.saturation),
                        range: 0.6...1.5,
                        step: 0.02,
                        format: "%.2f"
                    )
                    .padding(14)

                    cardHairline(leading: 14)

                    sliderRow(
                        title: "White Balance (WB)",
                        hint: "Negative = cooler · Positive = warmer",
                        value: bindingFloat(\.color.wbTemperatureShift),
                        range: -1200...1200,
                        step: 25,
                        format: "%+.0f K"
                    )
                    .padding(14)
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardSurface))
            }
        }
    }

    // MARK: - Tier 2: Chuyên sâu (Full LMC 8.4 Libpatcher + Live Tone Curve Canvas)

    private var advancedTuningSections: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Libpatcher Core Tuning")

            VStack(spacing: 0) {
                let all = AdvancedSection.allCases
                ForEach(Array(all.enumerated()), id: \.element.id) { index, section in
                    let isExpanded = (expandedSection == section)

                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.easeInOut(duration: 0.20)) {
                                expandedSection = isExpanded ? nil : section
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Text(section.rawValue)
                                    .font(.system(size: 14.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.42))
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if isExpanded {
                            advancedSectionBody(for: section)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 16)
                        }
                    }

                    if index < all.count - 1 {
                        cardHairline(leading: 14)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardSurface)
            )
        }
    }

    @ViewBuilder
    private func advancedSectionBody(for section: AdvancedSection) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch section {
            case .capture:
                intSliderRow(title: "Số khung gộp (Burst)", value: bindingInt(\.capture.frameCount), range: 4...16, unit: " frames")
                sliderRow(title: "Exposure Bias (EV)", hint: nil, value: bindingFloat(\.capture.exposureBiasEV), range: -2.0...0.5, step: 0.05, format: "%+.2f EV")
                sliderRow(
                    title: "Min Handheld Shutter",
                    hint: nil,
                    value: Binding(
                        get: { Float(1.0 / max(1.0 / 2000.0, draftConfig.capture.minHandheldShutterSeconds)) },
                        set: { next in
                            draftConfig.capture.minHandheldShutterSeconds = 1.0 / Double(max(4.0, min(1000.0, next)))
                            commitLiveEdit()
                        }
                    ),
                    range: 4...500,
                    step: 2,
                    format: "1/%.0fs"
                )
                intSliderRow(title: "Highlight Recovery Frames", value: bindingInt(\.capture.highlightRecoveryFrames), range: 0...3, unit: " frames")
                HStack {
                    Text("Also Save 16-bit Linear DNG")
                        .font(.system(size: 13.5))
                        .foregroundColor(.white.opacity(0.84))
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { draftConfig.capture.saveMergedLinearDNG },
                        set: { v in draftConfig.capture.saveMergedLinearDNG = v; commitLiveEdit() }
                    ))
                    .labelsHidden()
                    .toggleStyle(AlignCleanToggleStyle())
                }

            case .merge:
                sliderRow(title: "Wiener Merge Strength", hint: nil, value: bindingFloat(\.merge.temporalMergeStrength), range: 0.30...4.0, step: 0.05, format: "%.2f")
                sliderRow(title: "Ghost Rejection Strictness", hint: nil, value: bindingFloat(\.merge.ghostRejectionStrictness), range: 0.20...2.5, step: 0.05, format: "%.2f")
                sliderRow(title: "Micro-Detail (Sabre)", hint: nil, value: bindingFloat(\.merge.sabreDetailAccumulation), range: 0.0...1.0, step: 0.02, format: "%.2f")
                sliderRow(title: "DFT Spatial Pre-Filter", hint: "0.00 = temporal only, sharpest", value: bindingFloat(\.merge.spatialPreMergeDenoise), range: 0.0...1.0, step: 0.02, format: "%.2f")
                sliderRow(title: "Hệ số nhiễu Shot (Alpha)", hint: nil, value: bindingFloat(\.merge.noiseModelAlphaScale), range: 0.25...3.0, step: 0.05, format: "%.2fx")
                sliderRow(title: "Hệ số nhiễu Read (Beta)", hint: nil, value: bindingFloat(\.merge.noiseModelBetaScale), range: 0.25...3.0, step: 0.05, format: "%.2fx")

            case .denoise:
                sliderRow(title: "Chroma Denoise", hint: nil, value: bindingFloat(\.denoise.chromaDenoiseStrength), range: 0.0...1.5, step: 0.02, format: "%.2f")
                sliderRow(title: "Chroma Filter Radius", hint: nil, value: bindingFloat(\.denoise.chromaDenoiseRadius), range: 1.0...4.0, step: 0.1, format: "%.1f px")
                sliderRow(title: "Luma Denoise Strength", hint: nil, value: bindingFloat(\.denoise.lumaDenoiseStrength), range: 0.0...1.0, step: 0.02, format: "%.2f")
                sliderRow(title: "Luma Edge Preservation", hint: nil, value: bindingFloat(\.denoise.lumaEdgePreserve), range: 0.2...2.5, step: 0.05, format: "%.2f")
                sliderRow(title: "Preserve Natural Grain", hint: nil, value: bindingFloat(\.denoise.preserveFineGrain), range: 0.0...1.0, step: 0.02, format: "%.2f")

            case .sharpen:
                sliderRow(title: "Fine Sharpness (1px)", hint: nil, value: bindingFloat(\.sharpen.sharpnessFine), range: 0.0...2.0, step: 0.02, format: "%.2f")
                sliderRow(title: "Medium Sharpness (2–3px)", hint: nil, value: bindingFloat(\.sharpen.sharpnessMedium), range: 0.0...2.0, step: 0.02, format: "%.2f")
                sliderRow(title: "Micro-Contrast", hint: nil, value: bindingFloat(\.sharpen.microContrast), range: 0.0...1.5, step: 0.02, format: "%.2f")
                sliderRow(title: "Flat-Area Noise Threshold", hint: nil, value: bindingFloat(\.sharpen.sharpenNoiseThreshold), range: 0.0...0.06, step: 0.001, format: "%.3f")
                sliderRow(title: "Halo Clamp Limit", hint: nil, value: bindingFloat(\.sharpen.haloClampLimit), range: 0.005...0.12, step: 0.002, format: "%.3f")

            case .toneColor:
                // Live C++20 Tone Curve Graph
                DirectRAWToneCurveGraph(tone: draftConfig.tone)

                sliderRow(title: "Shadow Lift (LTM)", hint: nil, value: bindingFloat(\.tone.shadowLift), range: 0.0...1.5, step: 0.02, format: "%.2f")
                sliderRow(title: "Highlight Roll-off", hint: nil, value: bindingFloat(\.tone.highlightCompression), range: 0.0...1.5, step: 0.02, format: "%.2f")
                sliderRow(title: "Local Contrast (Laplacian)", hint: nil, value: bindingFloat(\.tone.localContrast), range: 0.0...1.5, step: 0.02, format: "%.2f")
                sliderRow(title: "Black Point", hint: nil, value: bindingFloat(\.tone.blackPoint), range: -0.05...0.08, step: 0.002, format: "%+.3f")
                sliderRow(title: "Midtone Gamma", hint: nil, value: bindingFloat(\.tone.midtoneGamma), range: 0.75...1.35, step: 0.01, format: "%.2f")
                sliderRow(title: "Curve · Shadows", hint: nil, value: bindingFloat(\.tone.curveShadows), range: -0.30...0.30, step: 0.01, format: "%+.2f")
                sliderRow(title: "Curve · Darks", hint: nil, value: bindingFloat(\.tone.curveDarks), range: -0.30...0.30, step: 0.01, format: "%+.2f")
                sliderRow(title: "Curve · Midtones", hint: nil, value: bindingFloat(\.tone.curveMidtones), range: -0.30...0.30, step: 0.01, format: "%+.2f")
                sliderRow(title: "Curve · Lights", hint: nil, value: bindingFloat(\.tone.curveLights), range: -0.30...0.30, step: 0.01, format: "%+.2f")
                sliderRow(title: "Curve · Highlights", hint: nil, value: bindingFloat(\.tone.curveHighlights), range: -0.30...0.30, step: 0.01, format: "%+.2f")

                cardHairline(leading: 0)

                sliderRow(title: "WB Temperature (K)", hint: nil, value: bindingFloat(\.color.wbTemperatureShift), range: -1500...1500, step: 25, format: "%+.0f K")
                sliderRow(title: "Green ↔ Magenta Tint", hint: nil, value: bindingFloat(\.color.wbTintShift), range: -50...50, step: 1, format: "%+.0f")
                sliderRow(title: "Saturation", hint: nil, value: bindingFloat(\.color.saturation), range: 0.5...1.6, step: 0.02, format: "%.2f")
                sliderRow(title: "Skin-Safe Vibrance", hint: nil, value: bindingFloat(\.color.vibrance), range: -0.5...0.8, step: 0.02, format: "%+.2f")
                sliderRow(title: "Red Gain", hint: nil, value: bindingFloat(\.color.redGain), range: 0.80...1.20, step: 0.01, format: "%.2f")
                sliderRow(title: "Green Gain", hint: nil, value: bindingFloat(\.color.greenGain), range: 0.80...1.20, step: 0.01, format: "%.2f")
                sliderRow(title: "Blue Gain", hint: nil, value: bindingFloat(\.color.blueGain), range: 0.80...1.20, step: 0.01, format: "%.2f")

                // 3D .cube LUT Selection & Import
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("3D LUT (.cube)")
                            .font(.system(size: 13.5))
                            .foregroundColor(.white.opacity(0.84))
                        Spacer()
                        Button("Nhập .cube") {
                            UISelectionFeedbackGenerator().selectionChanged()
                            isImportingLUT = true
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.86))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                        .buttonStyle(.plain)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            lutChip(label: "None", fileName: "")
                            ForEach(store.availableLUTFiles, id: \.self) { lut in
                                lutChip(label: lut.replacingOccurrences(of: ".cube", with: ""), fileName: lut)
                            }
                        }
                    }

                    if !draftConfig.color.lutFileName.isEmpty {
                        sliderRow(
                            title: "3D LUT Strength",
                            hint: nil,
                            value: bindingFloat(\.color.lutIntensity),
                            range: 0.0...1.0,
                            step: 0.02,
                            format: "%.2f"
                        )
                    }
                }
            }
        }
    }

    // MARK: - Collapsible Last-Shot Telemetry & Diagnostics Row

    private var lastShotDiagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.easeInOut(duration: 0.20)) {
                    isDiagnosticsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Text("Last Capture Diagnostics")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white.opacity(0.76))
                    Spacer()
                    if let diag = diagnosticsStore.lastShot {
                        Text("\(diag.bayerPhase) · \(Int(diag.elapsedMs.rounded()))ms")
                            .font(.system(size: 12.5))
                            .foregroundColor(.white.opacity(0.42))
                    }
                    Image(systemName: isDiagnosticsExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.40))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isDiagnosticsExpanded {
                cardHairline(leading: 14)
                if let diag = diagnosticsStore.lastShot {
                    VStack(alignment: .leading, spacing: 10) {
                        diagMetricRow("Lens & Format", "\(diag.lensName) · \(diag.pixelFormatFourCC) (\(diag.bayerPhase))")
                        diagMetricRow("Resolution & Time", "\(diag.outputWidth)×\(diag.outputHeight) · \(diag.mergedFrames)/\(diag.totalFrames) frames · \(Int(diag.elapsedMs.rounded()))ms")
                        diagMetricRow("Exposure & WB", "ISO \(Int(diag.iso.rounded())) · \(diag.formattedShutter) · \(Int(diag.solvedCCT.rounded()))K")
                        diagMetricRow("Raw ADU (min/p50/p98/max)", "\(diag.engine.rawMin) / \(diag.engine.rawP50) / \(diag.engine.rawP98) / \(diag.engine.rawMax)")
                        diagMetricRow(
                            "Bit Alignment & Levels",
                            ">>\(diag.engine.appliedRightShift) · BL \(Int(diag.engine.dngBlackLevelMean.rounded())) · WL \(Int(diag.engine.dngWhiteLevel.rounded()))→\(Int(diag.engine.effectiveWhiteLevel.rounded()))"
                        )
                        diagMetricRow(
                            "Gain & BaseEV",
                            String(format: "Base %+.2f EV · Gain %.2f→%.2f", diag.engine.dngBaselineExposureEV, diag.engine.rawColorScienceGain, diag.engine.governedExposureGain)
                        )
                        diagMetricRow(
                            "BGRA Output & EXIF",
                            String(format: "Luma %.2f (clip %.1f%%) · EXIF %@", diag.engine.outputLumaMean, diag.engine.outputWhiteClipRatio * 100, diag.hasExifCameraInfo ? "Full" : "Basic")
                        )

                        Button {
                            UIPasteboard.general.string = diag.formattedReport
                            UISelectionFeedbackGenerator().selectionChanged()
                            toastMessage = "Diagnostics copied"
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12.5))
                                Text("Copy Diagnostics")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundColor(.white.opacity(0.86))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.white.opacity(0.08))
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                    .padding(14)
                } else {
                    Text("No Direct RAW captures in this session yet.")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.45))
                        .padding(14)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(cardSurface)
        )
    }

    // MARK: - Clean Flat Primitives

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .regular))
            .foregroundColor(.white.opacity(0.46))
            .padding(.horizontal, 4)
    }

    private func cardHairline(leading: CGFloat) -> some View {
        Rectangle()
            .fill(dividerColor)
            .frame(height: 0.5)
            .padding(.leading, leading)
    }

    private func diagMetricRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundColor(.white.opacity(0.50))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.white.opacity(0.88))
                .multilineTextAlignment(.trailing)
        }
    }

    private func lutChip(label: String, fileName: String) -> some View {
        let isPicked = (draftConfig.color.lutFileName == fileName)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            draftConfig.color.lutFileName = fileName
            if fileName.isEmpty {
                draftConfig.color.lutIntensity = 0.0
            } else if draftConfig.color.lutIntensity < 0.05 {
                draftConfig.color.lutIntensity = 0.75
            }
            commitLiveEdit()
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: isPicked ? .semibold : .regular))
                .foregroundColor(isPicked ? .black : .white.opacity(0.76))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isPicked ? Color.white : Color.white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
    }

    private func sliderRow(
        title: String,
        hint: String?,
        value: Binding<Float>,
        range: ClosedRange<Float>,
        step: Float,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.88))
                Spacer(minLength: 8)
                Text(String(format: format, locale: Locale(identifier: "en_US_POSIX"), value.wrappedValue))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.76))
            }
            if let hint, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.42))
            }
            Slider(value: value, in: range, step: step)
                .tint(.white)
        }
    }

    private func intSliderRow(
        title: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        unit: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.88))
                Spacer(minLength: 8)
                Text("\(value.wrappedValue)\(unit)")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.76))
            }
            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Int($0.rounded()) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 1.0
            )
            .tint(.white)
        }
    }

    // MARK: - Unified Friendly Bindings (Basic Mode -> Coordinated Libpatcher Params)

    private var unifiedSharpnessBinding: Binding<Float> {
        Binding(
            get: {
                let s = (draftConfig.sharpen.sharpnessFine + draftConfig.sharpen.sharpnessMedium) * 0.5
                return max(0.0, min(1.6, s))
            },
            set: { next in
                draftConfig.sharpen.sharpnessFine = min(2.0, next * 1.15)
                draftConfig.sharpen.sharpnessMedium = min(2.0, next * 0.85)
                draftConfig.sharpen.microContrast = min(1.5, next * 0.42)
                draftConfig.sharpen.haloClampLimit = min(0.06, 0.026 + next * 0.015)
                commitLiveEdit()
            }
        )
    }

    private var unifiedHDRBinding: Binding<Float> {
        Binding(
            get: {
                let v = (draftConfig.tone.shadowLift + draftConfig.tone.highlightCompression) * 0.5
                return max(0.0, min(1.4, v))
            },
            set: { next in
                draftConfig.tone.shadowLift = min(1.5, next * 0.95)
                draftConfig.tone.highlightCompression = min(1.5, max(0.25, next * 1.05))
                draftConfig.tone.localContrast = min(1.5, 0.20 + next * 0.36)
                commitLiveEdit()
            }
        )
    }

    // MARK: - Live Draft Helpers

    private func bindingFloat(_ keyPath: WritableKeyPath<DirectRAWConfig, Float>) -> Binding<Float> {
        Binding(
            get: { draftConfig[keyPath: keyPath] },
            set: { next in
                draftConfig[keyPath: keyPath] = next
                commitLiveEdit()
            }
        )
    }

    private func bindingInt(_ keyPath: WritableKeyPath<DirectRAWConfig, Int>) -> Binding<Int> {
        Binding(
            get: { draftConfig[keyPath: keyPath] },
            set: { next in
                draftConfig[keyPath: keyPath] = next
                commitLiveEdit()
            }
        )
    }

    private func commitLiveEdit() {
        draftConfig.clampAll()
        store.applyLiveEdit(draftConfig)
        exportedXMLURL = store.exportTemporaryXMLFile(for: draftConfig)
    }

    private func loadConfigIntoDraft(_ config: DirectRAWConfig) {
        draftConfig = config
        exportedXMLURL = store.exportTemporaryXMLFile(for: config)
    }
}
