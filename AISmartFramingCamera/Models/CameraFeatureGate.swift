import Foundation

/// Danh sách các tính năng camera chịu kiểm soát điều kiện khả dụng (Capability Gating)
public enum CameraFeature: String, CaseIterable, Sendable {
    case aiComposition
    case livePhoto
    case ultraSharp
    case photoFormat
    case captureTimer
    case horizonLeveler
    case horizonLock
    case dualCamera
    case windowedZoom
    case aspectRatio
    case flash
    case cameraFlip
    case masterWatermark
    case videoQualityAndCodec
    case filmColor
    case photographicStyles
    case proPhoto
    case photobooth
}

/// Trạng thái khả dụng của một tính năng: cho phép bật hay bị khóa kèm điều kiện rõ ràng
public enum FeatureAvailability: Equatable, Sendable {
    case available
    case disabled(shortHint: String, detailReason: String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var shortHint: String? {
        if case .disabled(let hint, _) = self { return hint }
        return nil
    }

    public var detailReason: String? {
        if case .disabled(_, let reason) = self { return reason }
        return nil
    }
}

/// Ảnh chụp trạng thái camera dùng làm đầu vào thuần túy (pure function) để kiểm tra điều kiện
public struct CameraFeatureContext: Equatable, Sendable {
    public var isVideo: Bool
    public var isRecordingVideo: Bool
    public var isFrontCamera: Bool
    public var isDualCameraActive: Bool
    public var isDualCameraSupported: Bool
    public var isUltraSharpEnabled: Bool
    public var isWindowedZoomActive: Bool
    public var isHorizonLockEnabled: Bool
    public var isAISessionActive: Bool
    public var selectedPhotoFormat: PhotoSaveFormat
    public var canSwitchCamera: Bool

    public init(
        isVideo: Bool,
        isRecordingVideo: Bool,
        isFrontCamera: Bool,
        isDualCameraActive: Bool,
        isDualCameraSupported: Bool,
        isUltraSharpEnabled: Bool,
        isWindowedZoomActive: Bool,
        isHorizonLockEnabled: Bool,
        isAISessionActive: Bool,
        selectedPhotoFormat: PhotoSaveFormat,
        canSwitchCamera: Bool
    ) {
        self.isVideo = isVideo
        self.isRecordingVideo = isRecordingVideo
        self.isFrontCamera = isFrontCamera
        self.isDualCameraActive = isDualCameraActive
        self.isDualCameraSupported = isDualCameraSupported
        self.isUltraSharpEnabled = isUltraSharpEnabled
        self.isWindowedZoomActive = isWindowedZoomActive
        self.isHorizonLockEnabled = isHorizonLockEnabled
        self.isAISessionActive = isAISessionActive
        self.selectedPhotoFormat = selectedPhotoFormat
        self.canSwitchCamera = canSwitchCamera
    }
}

/// Bộ kiểm tra điều kiện khả dụng tập trung — một nguồn chân lý duy nhất cho Top Bar, Bảng 6 chấm, Bottom Deck & Cài đặt
public enum CameraFeatureGate {
    public static func availability(for feature: CameraFeature, in ctx: CameraFeatureContext) -> FeatureAvailability {
        switch feature {
        case .aiComposition:
            if ctx.isVideo {
                return .disabled(shortHint: "Photo Mode Only", detailReason: "AI Compose is only available in Photo mode")
            }
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording to use AI Compose")
            }
            return .available

        case .livePhoto:
            if ctx.isVideo {
                return .disabled(shortHint: "Photo Mode Only", detailReason: "Live Photo is only available in Photo mode")
            }
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording to toggle Live Photo")
            }
            return .available

        case .ultraSharp:
            if ctx.isVideo {
                return .disabled(shortHint: "Photo Mode Only", detailReason: "Ultra Sharp is only available in Photo mode")
            }
            if ctx.isFrontCamera {
                return .disabled(shortHint: "Rear Cam Only", detailReason: "Switch to Rear Camera for Ultra Sharp")
            }
            return .available

        case .photoFormat:
            if ctx.isVideo {
                return .disabled(shortHint: "Photo Mode Only", detailReason: "Photo format applies in Photo mode only")
            }
            return .available

        case .captureTimer:
            if ctx.isVideo {
                return .disabled(shortHint: "Photo Mode Only", detailReason: "Timer is only available in Photo mode")
            }
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Cannot change timer while recording")
            }
            return .available

        case .horizonLeveler:
            return .available

        case .horizonLock:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Stop Recording", detailReason: "Stop recording to toggle Horizon Lock")
            }
            return .available

        case .dualCamera:
            if !ctx.isDualCameraSupported {
                return .disabled(shortHint: "Unsupported", detailReason: "Device does not support MultiCam")
            }
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Stop Recording", detailReason: "Stop recording to toggle Dual Cam")
            }
            return .available

        case .windowedZoom:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Stop Recording", detailReason: "Stop recording to toggle Windowed Zoom")
            }
            return .available

        case .aspectRatio:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Stop Recording", detailReason: "Stop recording to change aspect ratio")
            }
            return .available

        case .flash:
            if ctx.isDualCameraActive {
                return .disabled(shortHint: "Disable Dual Cam", detailReason: "Flash is unavailable while Dual Cam is active")
            }
            if ctx.isVideo && ctx.isFrontCamera {
                return .disabled(shortHint: "Rear Cam Only", detailReason: "Front camera has no LED flash for video")
            }
            return .available

        case .cameraFlip:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording to switch cameras")
            }
            if ctx.isDualCameraActive {
                return .disabled(shortHint: "Disable Dual Cam", detailReason: "Turn off Dual Cam to switch cameras")
            }
            if !ctx.canSwitchCamera {
                return .disabled(shortHint: "Busy", detailReason: "Please wait for camera operation to finish")
            }
            return .available

        case .masterWatermark:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Stop Recording", detailReason: "Stop recording to toggle Master Frame")
            }
            return .available

        case .videoQualityAndCodec:
            if !ctx.isVideo {
                return .disabled(shortHint: "Video Mode Only", detailReason: "Available in Video mode only")
            }
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording to change resolution or codec")
            }
            return .available

        case .filmColor:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Stop Recording", detailReason: "Stop recording to change film look")
            }
            return .available

        case .photographicStyles:
            if ctx.isVideo {
                return .disabled(shortHint: "Photo Mode Only", detailReason: "Photographic Styles work in Photo & Pro modes for exact color match")
            }
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording to adjust Photographic Styles")
            }
            return .available

        case .proPhoto:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording to enter Pro Photo mode")
            }
            if ctx.isDualCameraActive {
                return .disabled(shortHint: "Disable Dual Cam", detailReason: "Turn off Dual Cam to use Pro Photo mode")
            }
            return .available

        case .photobooth:
            if ctx.isRecordingVideo {
                return .disabled(shortHint: "Recording", detailReason: "Stop recording before opening Photobooth")
            }
            if ctx.isDualCameraActive {
                return .disabled(shortHint: "Disable Dual Cam", detailReason: "Turn off Dual Cam to use Photobooth")
            }
            return .available
        }
    }
}
