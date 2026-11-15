import Foundation
import XCTest
@testable import OKMoment

final class BeautyTemporalTests: XCTestCase {
    private func observation(nonrigid: CGFloat = 0, pitch: Float = 0, yaw: Float = 0, roll: Float = 0,
                             translation: CGPoint = .zero) throws -> ModelBeautyAnalysis {
        var points = [CGPoint](repeating: CGPoint(x: 0.5,y: 0.5),count:282)
        for i in 0...32 {
            let angle = CGFloat(i)/32*CGFloat.pi
            points[i] = CGPoint(x:0.5-0.25*cos(angle),y:0.35+0.4*sin(angle))
        }
        points[71] = CGPoint(x:0.73,y:0.28); points[64] = CGPoint(x:0.27,y:0.28)
        points[104] = CGPoint(x:0.4,y:0.4); points[105] = CGPoint(x:0.6,y:0.4)
        for i in points.indices {
            if ![4,28,16,104,105].contains(i) { points[i].y += nonrigid }
            points[i].x += translation.x; points[i].y += translation.y
        }
        let contour = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(
            boundary:[2,6,10,13,16,19,22,26,30,71,64].map { points[$0] },
            jawLeft:points[10],jawRight:points[22],mouth:points[84]))
        let shape = ModelBeautyAnalysis.Face.ShapeGeometry(points282:points,sdkYawDegrees:yaw,
            sdkRollDegrees:roll,sdkPitchDegrees:pitch)
        return .init(faces:[.init(left:points[4],right:points[28],chin:points[16],
            leftEye:points[104],rightEye:points[105],contour:contour,shape:shape)],texture:nil)
    }

    private func timeline() -> ModelBeautyPreviewTimeline {
        var value = ModelBeautyPreviewTimeline()
        value.configure(faces:true,tone:true)
        return value
    }

    private func tone(_ byte: UInt8) -> ModelBeautyAnalysis {
        .init(faces:[],texture:Data(repeating:byte,count:288*384*4))
    }

    func testNonrigidStepWithFixedFiveAnchorsReachesNinetyPercentWithinOneObservationAndFiftyMilliseconds() throws {
        let old = try observation(), next = try observation(nonrigid:0.05)
        let baseline = old.faces[0].shape!.points282[84].y
        var value = timeline()
        value.receive(faces:old.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
        var reached: Double?
        for millisecond in 1...1000 {
            let now = Double(millisecond)/1000
            if [240,440,640,840].contains(millisecond) {
                value.receive(faces:next.faces,tone:nil,sourceAt:now-0.04,completedAt:now,strength:1,imageAspect:0.75)
                if millisecond == 240 { XCTAssertEqual(value.geometryMotion,1,accuracy:0.00001) }
            }
            if let point = value.analysis(at:now).faces.first?.shape?.points282[84],
               point.y-baseline >= 0.05*0.9, reached == nil { reached = now-0.001 }
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(reached),0.20+0.04+0.05)
        print("OK_TEMPORAL nonrigid_T90=\(try XCTUnwrap(reached)) observation=0.20 inference=0.04")
        XCTAssertEqual(value.analysis(at:1).faces[0].shape!.points282[84].y,
                       next.faces[0].shape!.points282[84].y,accuracy:0.0005)
    }

    func testPitchFastPathKeepsCompleteGeometryContourAndNeckAnchorsInPhase() throws {
        let old = try observation(), next = try observation(nonrigid:0.002,pitch:12,
            translation:CGPoint(x:0,y:0.002))
        var value = timeline()
        value.receive(faces:old.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
        value.receive(faces:next.faces,tone:nil,sourceAt:0.2,completedAt:0.24,strength:1,imageAspect:0.75)
        XCTAssertEqual(value.geometryMotion,1,accuracy:0.00001)
        let face = try XCTUnwrap(value.analysis(at:0.26).faces.first)
        let shape = try XCTUnwrap(face.shape), contour = try XCTUnwrap(face.contour)
        XCTAssertEqual(face.chin,shape.points282[16])
        XCTAssertEqual(face.leftEye,shape.points282[104])
        XCTAssertEqual(face.rightEye,shape.points282[105])
        XCTAssertEqual(contour.boundary[4],face.chin)
        let pointProgress = (shape.points282[84].y-old.faces[0].shape!.points282[84].y)/0.004
        XCTAssertEqual(CGFloat(shape.sdkPitchDegrees)/12,pointProgress,accuracy:0.000001)
        XCTAssertGreaterThan(shape.sdkPitchDegrees,0)
        XCTAssertLessThan(shape.sdkPitchDegrees,12)
        let defaultPitch = ModelBeautyAnalysis.Face.ShapeGeometry(points282:[],sdkYawDegrees:0,sdkRollDegrees:0)
        XCTAssertEqual(defaultPitch.sdkPitchDegrees,0)
    }

    func testToneOnlyUpdatesCannotRestartOrChangeGeometryTrajectory() throws {
        let old = try observation(), next = try observation(nonrigid:0.01,pitch:2)
        var control = timeline()
        control.receive(faces:old.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
        control.receive(faces:next.faces,tone:nil,sourceAt:0.2,completedAt:0.24,strength:1,imageAspect:0.75)
        var colored = control
        colored.receive(faces:nil,tone:tone(155),sourceAt:0.26,completedAt:0.30,strength:1,imageAspect:0.75)
        for now in stride(from:0.30,through:0.55,by:0.01) {
            let a = try XCTUnwrap(control.analysis(at:now).faces.first)
            let b = try XCTUnwrap(colored.analysis(at:now).faces.first)
            XCTAssertEqual(a.chin,b.chin); XCTAssertEqual(a.leftEye,b.leftEye)
            XCTAssertEqual(a.gain,b.gain)
            XCTAssertEqual(a.shape?.points282,b.shape?.points282)
            XCTAssertEqual(a.shape?.sdkPitchDegrees,b.shape?.sdkPitchDegrees)
            XCTAssertEqual(a.contour?.boundary,b.contour?.boundary)
            XCTAssertEqual(a.contour?.mask,b.contour?.mask)
        }
        XCTAssertEqual(colored.analysis(at:0.55).averageTexture?.first,155)
        XCTAssertNil(control.analysis(at:0.55).averageTexture)
    }

    func testPitchMetadataSurvivesAnalysisAdaptersAndLegacySmoothing() throws {
        let old = try observation(), next = try observation(nonrigid:0.002,pitch:10)
        let adapted = [next.configured(faces:true,texture:false), next.updating(tone:tone(140)),
                       next.usingCapturedTone(Data([150,150,150,255]))]
        for value in adapted { XCTAssertEqual(value.faces.first?.shape?.sdkPitchDegrees,10) }
        XCTAssertEqual(next.transitioning(from:old,fraction:0.5).faces.first?.shape?.sdkPitchDegrees,5)
        XCTAssertEqual(try XCTUnwrap(next.stabilized(previous:old).faces.first?.shape?.sdkPitchDegrees),7,accuracy:0.00001)
        XCTAssertGreaterThan(try XCTUnwrap(next.stabilizingLiveGeometry(previous:old,interval:0.2,
            slimStrength:1,rawPrevious:old,imageAspect:0.75).faces.first?.shape?.sdkPitchDegrees),9.9)
    }

    func testStationaryNoiseRetainsStrongDampingAndDoesNotTriggerMotion() throws {
        for period in [0.2,0.12,0.075] {
            var value = timeline()
            let base = try observation(), baseline = base.faces[0].shape!.points282[84].x
            value.receive(faces:base.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
            var rawSquare = CGFloat(0), filteredSquare = CGFloat(0)
            for frame in 1...40 {
                let noise: CGFloat = frame.isMultiple(of:2) ? 0.001 : -0.001
                let raw = try observation(pitch:Float(noise*150),translation:CGPoint(x:noise,y:0))
                let sourceAt = Double(frame)*period
                value.receive(faces:raw.faces,tone:nil,sourceAt:sourceAt,completedAt:sourceAt+0.04,strength:1,imageAspect:0.75)
                XCTAssertLessThan(value.geometryMotion,0.01)
                if frame > 10 {
                    let filtered = try XCTUnwrap(value.analysis(at:sourceAt+0.04+period*0.9).faces.first?.shape?.points282[84].x)
                    rawSquare += noise*noise; filteredSquare += (filtered-baseline)*(filtered-baseline)
                }
            }
            let ratio = sqrt(filteredSquare/rawSquare)
            print("OK_TEMPORAL stationary_period=\(period) filtered_to_raw_RMS=\(ratio)")
            XCTAssertLessThan(ratio,0.6)
        }
    }

    func testEightDegreesPerSecondPitchRampTracksAndSettlesWithoutContinuedMorphing() throws {
        for period in [0.12,0.075] {
            var value = timeline()
            let base = try observation(), baseline = base.faces[0].shape!.points282[84].y
            value.receive(faces:base.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
            var maximumLag = 0.0
            let rampDuration = 3.0, velocity = 0.02
            let updates = (1...Int(3.6/period)).map { Double($0)*period }
            var nextUpdate = 0
            for millisecond in 41...3600 {
                let now = Double(millisecond)/1000
                if nextUpdate < updates.count, now+1e-9 >= updates[nextUpdate]+0.04 {
                    let sourceAt = updates[nextUpdate], phase = min(rampDuration,sourceAt)
                    let raw = try observation(nonrigid:CGFloat(phase*0.015),pitch:Float(phase*8),
                        translation:CGPoint(x:0,y:phase*0.005))
                    value.receive(faces:raw.faces,tone:nil,sourceAt:sourceAt,completedAt:now,strength:1,imageAspect:0.75)
                    if sourceAt <= rampDuration, nextUpdate >= 1 { XCTAssertGreaterThan(value.geometryMotion,0.99) }
                    nextUpdate += 1
                }
                if now >= 0.8, now <= 2.9 {
                    let displayed = try XCTUnwrap(value.analysis(at:now).faces.first?.shape?.points282[84].y)
                    maximumLag = max(maximumLag,Double(baseline+CGFloat(now*velocity)-displayed)/velocity)
                }
                if abs(now-(rampDuration+period+0.09)) < 0.0005 {
                    let displayed = try XCTUnwrap(value.analysis(at:now).faces.first?.shape?.points282[84].y)
                    XCTAssertEqual(displayed,baseline+CGFloat(rampDuration*velocity),accuracy:0.0005)
                }
            }
            print("OK_TEMPORAL pitch_rate=8 period=\(period) maximum_ramp_lag=\(maximumLag)")
            XCTAssertLessThanOrEqual(maximumLag,period+0.04+0.05)
            // <0.5% of the 24° motion; the point-space stop check above is
            // tighter than half a normalized-image pixel at 1000px height.
            XCTAssertEqual(value.analysis(at:3.6).faces[0].shape!.sdkPitchDegrees,24,accuracy:0.1)
        }
    }

    func testHalfDegreeAlternatingPoseWithOnePixelPointNoiseCannotSelfTriggerAngularFastPath() throws {
        for period in [0.12,0.075] {
            var value = timeline()
            let base = try observation(), baseline = base.faces[0].shape!.points282[84]
            value.receive(faces:base.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
            var rawSquare = CGFloat(0), filteredSquare = CGFloat(0), maxMotion: Float = 0
            for frame in 1...50 {
                let sign: CGFloat = frame.isMultiple(of:2) ? 1 : -1
                let noise = sign/640
                let raw = try observation(pitch:Float(sign*0.5),yaw:Float(sign*0.4),roll:Float(sign*0.2),
                    translation:CGPoint(x:noise,y:noise))
                let sourceAt = Double(frame)*period
                value.receive(faces:raw.faces,tone:nil,sourceAt:sourceAt,completedAt:sourceAt+0.04,strength:1,imageAspect:0.75)
                maxMotion = max(maxMotion,value.geometryMotion)
                XCTAssertLessThan(value.geometryMotion,0.25,"Alternating Pose cannot start the angular fast path")
                if frame > 10 {
                    let point = try XCTUnwrap(value.analysis(at:sourceAt+0.04+period*0.9).faces.first?.shape?.points282[84])
                    rawSquare += noise*noise*2
                    filteredSquare += (point.x-baseline.x)*(point.x-baseline.x)+(point.y-baseline.y)*(point.y-baseline.y)
                }
            }
            let ratio = sqrt(filteredSquare/rawSquare)
            print("OK_TEMPORAL half_degree_noise_period=\(period) motion_max=\(maxMotion) filtered_to_raw_RMS=\(ratio)")
            XCTAssertLessThan(ratio,0.6)
        }
    }

    func testSourceAspectPreservesPixelMotionAndRawBaselineDoesNotContainFilterLag() throws {
        let old = try observation()
        let x = try observation(translation:CGPoint(x:0.01/0.75,y:0))
        let y = try observation(translation:CGPoint(x:0,y:0.01))
        XCTAssertEqual(x.liveGeometryMotion(previousRaw:old,interval:0.2,imageAspect:0.75),
                       y.liveGeometryMotion(previousRaw:old,interval:0.2,imageAspect:0.75),accuracy:0.00001)
        let raw = try observation(nonrigid:0.05,pitch:10)
        let lagging = old
        let unchanged = raw.stabilizingLiveGeometry(previous:lagging,interval:0.2,
            slimStrength:1,rawPrevious:raw,imageAspect:0.75)
        XCTAssertEqual(raw.liveGeometryMotion(previousRaw:raw,interval:0.2,imageAspect:0.75),0)
        let fraction = (unchanged.faces[0].shape!.points282[84].y-old.faces[0].shape!.points282[84].y)/0.05
        XCTAssertEqual(fraction,1-exp(-0.2/0.46),accuracy:0.000001)
    }

    func testOneMissHoldsTwoMissesFadeAndReappearanceCannotBlendOldSubject() throws {
        let old = try observation(), replacement = try observation(nonrigid:0.04,pitch:-15)
        var value = timeline()
        value.receive(faces:old.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
        value.receive(faces:[],tone:nil,sourceAt:0.2,completedAt:0.24,strength:1,imageAspect:0.75)
        XCTAssertTrue(value.hasFace)
        XCTAssertEqual(value.analysis(at:0.3).faces[0].shape!.points282,old.faces[0].shape!.points282)
        value.receive(faces:[],tone:nil,sourceAt:0.4,completedAt:0.44,strength:1,imageAspect:0.75)
        XCTAssertFalse(value.hasFace)
        XCTAssertTrue(value.analysis(at:0.61).faces.isEmpty)
        value.receive(faces:replacement.faces,tone:nil,sourceAt:0.6,completedAt:0.64,strength:1,imageAspect:0.75)
        XCTAssertEqual(value.analysis(at:0.65).faces[0].shape!.points282,replacement.faces[0].shape!.points282)
        XCTAssertEqual(value.analysis(at:0.65).faces[0].shape!.sdkPitchDegrees,-15)
        value.configure(faces:false,tone:true)
        XCTAssertTrue(value.analysis(at:0.7).faces.isEmpty)
        value.configure(faces:true,tone:true)
        XCTAssertFalse(value.hasFace)
        value.reset()
        XCTAssertTrue(value.analysis(at:1).faces.isEmpty)
    }

    func testExpiredObservationsAndChangedImagePlaneDoNotReuseRawHistory() throws {
        let old = try observation(), next = try observation(nonrigid:0.02,pitch:15)
        var value = timeline()
        value.receive(faces:old.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
        XCTAssertTrue(value.analysis(at:0.79).faces.isEmpty)
        value.receive(faces:next.faces,tone:nil,sourceAt:0.8,completedAt:0.84,strength:1,imageAspect:0.75)
        XCTAssertEqual(value.analysis(at:0.85).faces[0].shape!.points282,next.faces[0].shape!.points282)
        value.receive(faces:old.faces,tone:nil,sourceAt:1.0,completedAt:1.04,strength:1,imageAspect:1)
        XCTAssertEqual(value.geometryMotion,0)
        XCTAssertEqual(value.analysis(at:1.05).faces[0].shape!.points282,old.faces[0].shape!.points282)
    }

    func testBackpressureAtTwoHundredFiftyMillisecondsDoesNotPeriodicallyFadeValidGeometry() throws {
        let raw = try observation()
        var value = timeline()
        let cost = 0.25, sourceInterval = cost*2.5
        var observationIndex = 0, minimumGain = CGFloat(1)
        for millisecond in 0...3200 {
            let now = Double(millisecond)/1000
            if observationIndex <= 4, now+1e-9 >= Double(observationIndex)*sourceInterval+cost {
                let sourceAt = Double(observationIndex)*sourceInterval
                value.receive(faces:raw.faces,tone:nil,sourceAt:sourceAt,completedAt:now,strength:1,imageAspect:0.75)
                observationIndex += 1
            }
            if now >= 0.44 {
                let face = try XCTUnwrap(value.analysis(at:now).faces.first)
                minimumGain = min(minimumGain,face.gain)
                XCTAssertEqual(face.gain,1,accuracy:0.000001)
                XCTAssertEqual(face.shape!.points282,raw.faces[0].shape!.points282)
            }
        }
        let lastSource = 4*sourceInterval
        XCTAssertTrue(value.analysis(at:lastSource+1).faces.isEmpty)
        XCTAssertTrue(value.analysis(at:lastSource+1.1).faces.isEmpty)
        print("OK_TEMPORAL slow_cost=\(cost) source_interval=\(sourceInterval) minimum_gain=\(minimumGain) cleared_age=1.0")
    }

    func testDefaultExpiryAndExplicitMissesStayUnchangedWithBoundedSlowGrace() throws {
        let raw = try observation()
        var fast = timeline()
        fast.receive(faces:raw.faces,tone:nil,sourceAt:0,completedAt:0.04,strength:1,imageAspect:0.75)
        XCTAssertEqual(fast.analysis(at:0.62).faces[0].gain,1,accuracy:0.000001)
        XCTAssertEqual(fast.analysis(at:0.70).faces[0].gain,0.5,accuracy:0.000001)
        XCTAssertTrue(fast.analysis(at:0.78).faces.isEmpty)

        var slow = timeline()
        slow.receive(faces:raw.faces,tone:nil,sourceAt:0,completedAt:0.25,strength:1,imageAspect:0.75)
        slow.receive(faces:[],tone:nil,sourceAt:0.30,completedAt:0.55,strength:1,imageAspect:0.75)
        XCTAssertTrue(slow.hasFace)
        XCTAssertEqual(slow.analysis(at:0.60).faces[0].gain,1,accuracy:0.000001)
        slow.receive(faces:[],tone:nil,sourceAt:0.40,completedAt:0.65,strength:1,imageAspect:0.75)
        XCTAssertFalse(slow.hasFace)
        XCTAssertEqual(slow.analysis(at:0.73).faces[0].gain,0.5,accuracy:0.000001)
        XCTAssertTrue(slow.analysis(at:0.82).faces.isEmpty)

        var tooSlow = timeline()
        tooSlow.receive(faces:raw.faces,tone:nil,sourceAt:0,completedAt:1.2,strength:1,imageAspect:0.75)
        XCTAssertTrue(tooSlow.analysis(at:1.2).faces.isEmpty,"Arrival cannot revive an already one-second-old transform")
    }
}
