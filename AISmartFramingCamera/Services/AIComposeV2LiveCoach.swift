//
//  AIComposeV2LiveCoach.swift
//  AISmartFramingCamera
//
//  Real-Time Editorial Coach & 0–100 Live Composition Score Calculator for AI Compose 2.
//  Translates 120Hz C++20 3D Optical Director state (`NCV2DirectorStateC`) + 15Hz live frame
//  aesthetics (`NCV2LiveFrameMetricsC`) + active photographic plan into calm, authoritative
//  Vietnamese photography feedback and a smooth 0–100 Composition Score Meter.
//  Zero robotic pan-command ping-pong ("sang trái / sang phải / lên / xuống").
//

import Foundation
import CoreGraphics

public enum AIComposeV2LiveCoach {
    // MARK: - 120Hz 3D Optical Director -> Live Coaching & 0..100 Score Meter

    public static func evaluate(
        directorState: NCV2DirectorStateC,
        liveMetrics: NCV2LiveFrameMetricsC,
        plan: AIComposeV2Plan,
        currentZoom: CGFloat,
        rollDegrees: Double
    ) -> AIComposeV2CoachingUpdate {
        let phase = AIComposeV2AlignmentPhase(nativePhase: directorState.alignPhase)
        let subjectRect = directorState.subjectRect
        let clipped = AIComposeV2EdgeClip.detect(for: subjectRect, margin: 0.022)
        let needsZoom = abs(plan.recommendedZoom - currentZoom) >= 0.22
        let horizonSensitive = plan.genre.isHorizonSensitive || isHorizonSensitiveGuideline(plan.guideline)
        let rollPenalty = horizonSensitive && abs(rollDegrees) > 3.8

        let isAligned = (phase == .locked || phase == .ready) && !rollPenalty
        let isReady = (phase == .ready) && !rollPenalty

        // Compute smooth 0..100 Composition Score Breakdown from real optical & perceptual signals
        let alignmentPts: Int = {
            if isReady { return 98 }
            if isAligned { return max(92, Int((Double(directorState.alignmentScore) * 100.0).rounded())) }
            return Int((max(0.08, min(0.92, Double(directorState.alignmentScore))) * 100.0).rounded())
        }()

        let horizonPts: Int = {
            let absRoll = abs(rollDegrees)
            if absRoll <= 1.2 { return 100 }
            let weight = horizonSensitive ? 9.5 : 4.2
            return max(30, min(100, Int((100.0 - (absRoll - 1.2) * weight).rounded())))
        }()

        let borderPts = max(25, min(100, Int((Double(liveMetrics.borderCleanliness) * 100.0).rounded())))
        let exposurePts = max(30, min(100, Int((Double(liveMetrics.exposureQuality) * 100.0).rounded())))
        let framingBase = max(0.50, min(0.98, plan.compositeScore * 0.65 + plan.opticalScore * 0.35))
        let clipDeduct = clipped.isEmpty ? 0.0 : 0.16
        let framingPts = max(35, min(100, Int(((framingBase - clipDeduct) * 100.0).rounded())))

        let scoreBreakdown = AIComposeV2ScoreBreakdown(
            alignmentScore: alignmentPts,
            horizonScore: horizonPts,
            borderCleanScore: borderPts,
            framingScore: framingPts,
            exposureScore: exposurePts
        )

        // Compose calm, non-flickering Vietnamese editorial note (2D aim is handled visually by the 3D diamond!)
        let instruction: String = {
            if isReady {
                if needsZoom {
                    return "Centered · Try \(AIComposeV2FocalOptics.compactFocalChip(plan.recommendedZoom))"
                }
                return "Framed · Tap to shoot"
            }
            if isAligned {
                return "Hold steady…"
            }
            if phase == .offscreen || directorState.isAimOnScreen == 0 {
                return "Follow arrow to target"
            }
            if rollPenalty {
                return "Level the horizon"
            }
            if !clipped.isEmpty {
                return conciseClipNote(clipped: clipped, subject: plan.subject)
            }
            if phase == .fineTuning && directorState.aimErrorDegrees <= 4.5 {
                return "Almost aligned · Adjust slightly"
            }
            return plan.initialCoachingText
        }()

        let progress = isReady
            ? 1.0
            : (isAligned ? max(0.94, Double(directorState.alignmentScore)) : max(0.05, min(0.92, Double(directorState.alignmentScore))))

        return AIComposeV2CoachingUpdate(
            instruction: instruction,
            alignmentProgress: progress,
            alignmentError: Double(directorState.aimErrorNorm),
            isAligned: isAligned,
            isReadyToCapture: isReady,
            clippedEdges: clipped,
            needsZoomAction: needsZoom,
            recommendedZoom: plan.recommendedZoom,
            liveSubjectAnchor: directorState.subjectAnchorPoint,
            rollDegrees: rollDegrees,
            filteredAimPoint: directorState.filteredAimPoint,
            rawAimPoint: directorState.rawAimPoint,
            isAimOnScreen: directorState.isAimOnScreen != 0,
            aimErrorDegrees: Double(directorState.aimErrorDegrees),
            alignPhase: phase,
            scoreBreakdown: scoreBreakdown,
            isVisualVerified: directorState.isVisualVerified != 0,
            visualConfidence: Double(directorState.visualConfidence)
        )
    }

    // MARK: - Editorial Shot Tag & Genre/Lighting-Aware Insight Synthesis

    public static func composeStyleTag(
        subject: AIComposeV2Subject,
        genre: AIComposeV2Genre,
        guideline: CompositionGuideline,
        recommendedZoom: CGFloat,
        portraitCutLabel: String? = nil
    ) -> String {
        let mm = AIComposeV2FocalOptics.focalLengthMM(for: recommendedZoom)
        if let cut = portraitCutLabel, !cut.isEmpty {
            return "\(cut) \(mm)mm"
        }
        if genre == .groupPortrait {
            return "Group \(mm)mm"
        }
        if genre == .foodCulinary && recommendedZoom >= 1.5 {
            return "Food Close-up \(mm)mm"
        }
        if recommendedZoom >= 2.8 {
            return "Tele \(mm)mm"
        }
        if recommendedZoom >= 1.8 {
            return subject.isPortrait ? "Waist-Up \(mm)mm" : "Close-up \(mm)mm"
        }
        if recommendedZoom >= 1.35 {
            return "Tight \(mm)mm"
        }
        switch guideline {
        case .goldenSpiral: return "Xoắn ốc \(mm)mm"
        case .frameInFrame: return "Khung lồng \(mm)mm"
        case .convergingLines, .radialCenter, .radialUpperLeft, .radialUpperRight, .radialLowerLeft, .radialLowerRight:
            return "Depth \(mm)mm"
        case .centerVertical, .centerHorizontal, .cross, .circle:
            return "Symmetry \(mm)mm"
        case .oneThirdHorizontal, .twoThirdsHorizontal, .horizontalThirds:
            return "Wide \(mm)mm"
        default:
            return "\(guideline.shortLabel) · \(mm)mm"
        }
    }

    public static func composeEditorialInsight(
        subject: AIComposeV2Subject,
        genre: AIComposeV2Genre,
        guideline: CompositionGuideline,
        targetAnchor: CGPoint,
        currentZoom: CGFloat,
        recommendedZoom: CGFloat,
        signature: AIComposeV2SceneSignature
    ) -> String {
        if !subject.clippedEdges.isEmpty {
            return conciseClipNote(clipped: subject.clippedEdges, subject: subject)
        }
        let mm = AIComposeV2FocalOptics.focalLengthMM(for: recommendedZoom)
        let nameLower = subject.displayNameVietnamese.lowercased()
        let dist = Double(hypot(targetAnchor.x - subject.visualAnchor.x, targetAnchor.y - subject.visualAnchor.y))

        if recommendedZoom >= currentZoom + 0.45 {
            if genre == .portraitCloseup || genre == .portraitFullBody {
                return "Clean \(mm)mm compression isolates \(nameLower)"
            }
            if signature.borderClutterScore > 0.25 {
                return "Trims edge clutter at \(mm)mm"
            }
            return "Cleanly isolates \(nameLower) at \(mm)mm"
        }

        if dist <= 0.065 && abs(signature.horizonAngleDegrees) < 3.5 {
            if signature.lighting.character == .sideLitLeft || signature.lighting.character == .sideLitRight {
                return "Nice side light · Align to shoot"
            }
            return "Balanced framing · Align to shoot"
        }

        if genre == .groupPortrait {
            return "Fits the group with clean side margins"
        }
        if subject.isPortrait && abs(subject.gazeDirectionX) > 0.14 {
            return "Leaves breathing room for gaze"
        }
        if signature.lighting.character == .backLit {
            return "Keeps bright rim light around \(nameLower)"
        }

        switch guideline {
        case .convergingLines, .radialCenter, .radialUpperLeft, .radialUpperRight, .radialLowerLeft, .radialLowerRight:
            return "Draws the eye into perspective depth"
        case .frameInFrame:
            return "Natural framing highlights \(nameLower)"
        case .goldenSpiral:
            return "Guides the eye into the golden spiral"
        case .circle:
            return "Cleanly centers \(nameLower) in frame"
        case .centerVertical, .centerHorizontal, .cross:
            return "Emphasizes minimalist symmetry"
        case .oneThirdHorizontal, .twoThirdsHorizontal, .horizontalThirds:
            return "Balances sky and ground cleanly"
        case .compoundCurve:
            return "Follows a smooth leading curve"
        default:
            return "Place \(nameLower) on \(shortVietnameseGuidePhrase(guideline))"
        }
    }

    public static func isHorizonSensitiveGuideline(_ guideline: CompositionGuideline) -> Bool {
        switch guideline {
        case .oneThirdHorizontal, .twoThirdsHorizontal, .centerHorizontal,
             .horizontalThirds, .centerVertical, .cross, .grid4x4:
            return true
        default:
            return false
        }
    }

    public static func conciseClipNote(clipped: AIComposeV2EdgeClip, subject: AIComposeV2Subject) -> String {
        let nameLower = subject.displayNameVietnamese.lowercased()
        if clipped.contains(.left) { return "Widen left to fit \(nameLower)" }
        if clipped.contains(.right) { return "Widen right to fit \(nameLower)" }
        if clipped.contains(.top) { return "Add headroom above \(nameLower)" }
        if clipped.contains(.bottom) {
            return (subject.isPortrait || subject.isAnimal)
                ? "Include full legs of \(nameLower)"
                : "Include lower edge of \(nameLower)"
        }
        return "Fit all of \(nameLower) in frame"
    }

    public static func shortVietnameseGuidePhrase(_ g: CompositionGuideline) -> String {
        switch g {
        case .oneThirdVertical: return "left vertical third"
        case .twoThirdsVertical: return "right vertical third"
        case .centerVertical: return "center symmetry axis"
        case .centerHorizontal: return "center horizontal axis"
        case .oneThirdHorizontal: return "upper third line"
        case .twoThirdsHorizontal: return "lower third line"
        case .verticalThirds: return "vertical thirds"
        case .horizontalThirds: return "horizontal thirds"
        case .ruleOfThirds: return "rule-of-thirds point"
        case .phiGrid: return "golden ratio point"
        case .goldenSpiral: return "golden spiral focus"
        case .goldenTriangle: return "golden triangle"
        case .harmoniousTriangle: return "harmonious triangle"
        case .baroqueDiagonal: return "Baroque diagonal"
        case .diagonalTopLeft, .diagonalBottomLeft: return "main diagonal"
        case .triangleV: return "V-triangle"
        case .xDiagonal: return "X-diagonal center"
        case .cross: return "center crosshair"
        case .grid4x4: return "4×4 grid"
        case .circle: return "center circle"
        case .frameInFrame: return "center frame-in-frame"
        case .diamond: return "diamond frame"
        case .lArrangement: return "L-composition"
        case .convergingLines: return "vanishing point"
        case .radialCenter, .radialUpperLeft, .radialUpperRight, .radialLowerLeft, .radialLowerRight:
            return "radial center"
        case .compoundCurve: return "S-curve"
        case .off: return "the frame"
        }
    }
}
