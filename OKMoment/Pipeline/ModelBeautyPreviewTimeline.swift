import Foundation

/// Live-only observation history. Geometry and tone have independent clocks;
/// still-image analysis/rendering never passes through this state.
struct ModelBeautyPreviewTimeline {
    private var facesEnabled = false
    private var toneEnabled = false
    private var geometryPrevious = ModelBeautyAnalysis(faces: [], texture: nil)
    private var geometryTarget = ModelBeautyAnalysis(faces: [], texture: nil)
    private var tonePrevious = ModelBeautyAnalysis(faces: [], texture: nil)
    private var toneTarget = ModelBeautyAnalysis(faces: [], texture: nil)
    private var geometryChangedAt = 0.0
    private var toneChangedAt = 0.0
    private var geometryDuration = 0.18
    private var sourceFreshnessHoldAge = 0.62
    private var lastRaw: ModelBeautyAnalysis?
    private var lastRawSourceAt: Double?
    private var beforeLastRaw: ModelBeautyAnalysis?
    private var beforeLastRawSourceAt: Double?
    private var lastFaceSourceAt: Double?
    private var misses = 0
    private var aspect: CGFloat = 1
    private(set) var geometryMotion: Float = 0

    var hasFace: Bool { facesEnabled && !geometryTarget.faces.isEmpty }

    mutating func reset() { self = Self() }

    mutating func configure(faces: Bool, tone: Bool) {
        if faces != facesEnabled { clearGeometry() }
        if tone != toneEnabled {
            tonePrevious = .init(faces: [], texture: nil)
            toneTarget = .init(faces: [], texture: nil)
            toneChangedAt = 0
        }
        facesEnabled = faces
        toneEnabled = tone
    }

    private mutating func clearGeometry() {
        geometryPrevious = .init(faces: [], texture: nil)
        geometryTarget = .init(faces: [], texture: nil)
        geometryChangedAt = 0
        geometryDuration = 0.18
        sourceFreshnessHoldAge = 0.62
        lastRaw = nil; lastRawSourceAt = nil; lastFaceSourceAt = nil
        beforeLastRaw = nil; beforeLastRawSourceAt = nil
        geometryMotion = 0; misses = 0
    }

    /// nil faces means no face inference in this result. An explicit empty
    /// observation holds once; the second miss fades out and clears raw history.
    mutating func receive(faces: [ModelBeautyAnalysis.Face]?, tone: ModelBeautyAnalysis?,
                          sourceAt: Double, completedAt: Double, strength: Float, imageAspect: CGFloat) {
        guard sourceAt.isFinite, completedAt.isFinite, completedAt >= sourceAt else { return }
        if facesEnabled, let faces {
            let incomingAspect = imageAspect.isFinite && imageAspect > 0 ? imageAspect : 1
            if abs(incomingAspect-aspect) > max(0.001,aspect*0.001) { clearGeometry() }
            aspect = incomingAspect
            // An out-of-order observation cannot move an established subject
            // backwards in time. Tone still has its independent update below.
            if lastRawSourceAt == nil || sourceAt > lastRawSourceAt! {
                if faces.isEmpty {
                    misses = min(2,misses+1)
                    if misses == 2 {
                        geometryPrevious = geometry(at: completedAt)
                        geometryTarget = .init(faces: [], texture: nil)
                        geometryChangedAt = completedAt
                        geometryDuration = 0.16
                        lastRaw = nil; lastRawSourceAt = nil; lastFaceSourceAt = nil
                        beforeLastRaw = nil; beforeLastRawSourceAt = nil
                        geometryMotion = 0
                    }
                } else {
                    misses = 0
                    let raw = ModelBeautyAnalysis(faces: faces, texture: nil)
                    let interval = lastRawSourceAt.map { sourceAt-$0 } ?? 0.2
                    let cost = completedAt-sourceAt
                    // Bootstrap only: Worker currently backs off from sourceAt
                    // by min(.65, cost*2.5). Thereafter use the observed source
                    // interval, not a second copy of its scheduling policy.
                    let refreshInterval = lastRawSourceAt == nil ? min(0.65,cost*2.5) : interval
                    let nextHoldAge = max(0.62,min(0.92,refreshInterval+cost+0.04))
                    let previousClearAge = min(1.0,sourceFreshnessHoldAge+0.16)
                    let continuous = interval <= sourceFreshnessHoldAge &&
                        lastFaceSourceAt.map { completedAt-$0 < previousClearAge } == true && lastRaw.map {
                        raw.hasContinuousLiveFace(previous: $0,imageAspect: aspect)
                    } == true
                    let filtered: ModelBeautyAnalysis
                    if continuous, let previousRaw = lastRaw {
                        let previousInterval = lastRawSourceAt.flatMap { last in beforeLastRawSourceAt.map { last-$0 } }
                        geometryMotion = raw.liveGeometryMotion(previousRaw: previousRaw,
                            interval: interval,imageAspect: aspect,beforePreviousRaw:beforeLastRaw,
                            previousInterval:previousInterval)
                        filtered = raw.stabilizingLiveGeometry(previous: geometryTarget,
                            interval: interval,slimStrength: strength,rawPrevious: previousRaw,imageAspect: aspect,
                            rawBeforePrevious:beforeLastRaw,previousInterval:previousInterval)
                        geometryPrevious = geometry(at: completedAt)
                        beforeLastRaw = previousRaw; beforeLastRawSourceAt = lastRawSourceAt
                    } else {
                        // Reappearance, a new subject or a long gap must not
                        // interpolate from another person's stale landmark set.
                        geometryMotion = 0
                        filtered = raw
                        geometryPrevious = .init(faces: [], texture: nil)
                        beforeLastRaw = nil; beforeLastRawSourceAt = nil
                    }
                    geometryTarget = filtered
                    geometryChangedAt = completedAt
                    geometryDuration = 0.18+(0.045-0.18)*Double(geometryMotion)
                    sourceFreshnessHoldAge = nextHoldAge
                    lastRaw = raw; lastRawSourceAt = sourceAt; lastFaceSourceAt = sourceAt
                }
            }
        }
        if toneEnabled, let tone, tone.averageTexture != nil {
            tonePrevious = displayedTone(at: completedAt)
            toneTarget = tone.withoutFaces()
            toneChangedAt = completedAt
        }
    }

    private func geometry(at now: Double) -> ModelBeautyAnalysis {
        let t = min(1,max(0,(now-geometryChangedAt)/geometryDuration))
        let value = geometryTarget.transitioning(from: geometryPrevious,
            fraction: t*t*(3-2*t),imageAspect: aspect)
        if let sourceAt = lastFaceSourceAt, now-sourceAt > sourceFreshnessHoldAge, !value.faces.isEmpty {
            // Preserve .62 + .16 for normal inference. Slow observations get a
            // bounded arrival grace, never a transform older than one second.
            let clearAge = min(1.0,sourceFreshnessHoldAge+0.16)
            if now-sourceAt >= clearAge { return value.withoutFaces() }
            return value.withoutFaces().transitioning(from: value,
                fraction: (now-sourceAt-sourceFreshnessHoldAge)/(clearAge-sourceFreshnessHoldAge),imageAspect: aspect)
        }
        return value
    }

    private func displayedTone(at now: Double) -> ModelBeautyAnalysis {
        let t = min(1,max(0,(now-toneChangedAt)/0.18))
        return toneTarget.transitioning(from: tonePrevious,fraction: t*t*(3-2*t))
    }

    func analysis(at now: Double) -> ModelBeautyAnalysis {
        guard now.isFinite else { return .init(faces: [], texture: nil) }
        let faces = facesEnabled ? geometry(at: now).faces : []
        let base = ModelBeautyAnalysis(faces: faces, texture: nil)
        return toneEnabled ? base.updating(tone: displayedTone(at: now)) : base
    }
}
