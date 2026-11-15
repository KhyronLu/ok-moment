#!/bin/bash
# Runs shared Core Image / model / persistence tests on macOS without an iOS runtime.
# This does not validate UIKit, camera capture, Photos permissions, or device performance.
# Run from a normal macOS terminal: restrictive agent sandboxes can block Metal services
# and cause empty Core Image output. Request native execution for this script in that case.
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/okmoment-core-tests.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

mkdir -p "$TEST_ROOT/Sources/OKMoment" "$TEST_ROOT/Tests/OKMomentTests"
cat > "$TEST_ROOT/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "OKMoment",
    platforms: [.macOS(.v13)],
    products: [.library(name: "OKMoment", targets: ["OKMoment"])],
    targets: [.target(name: "OKMoment", resources: [.process("Resources")]),
              .testTarget(name: "OKMomentTests", dependencies: ["OKMoment"],
                          resources: [.process("Fixtures")])]
)
SWIFT

for source in \
    Recipe/BeautyParams.swift Recipe/CameraRecipe.swift Recipe/EditStack.swift Recipe/RecipeLibrary.swift Recipe/PajiColorParameters.swift Recipe/ViewfinderMetrics.swift Recipe/AutoAdjustment.swift \
    Pipeline/CubeLUTCache.swift Pipeline/ColorStyleLUT.swift Pipeline/PersonalRecipeRenderer.swift Pipeline/PersonalRecipeShaders.swift Pipeline/ImagePipeline.swift Pipeline/EnvironmentAnalysis.swift Pipeline/PhotoExportFormat.swift Pipeline/FaceDetectionDecode.swift Pipeline/FaceDetectionInput.swift Pipeline/FaceDetectionModel.swift Pipeline/FaceAlignmentInput.swift Pipeline/FaceAlignmentModel.swift Pipeline/TouliangRaster.swift Pipeline/TouliangModel.swift Pipeline/ModelBeautyAnalyzer.swift Pipeline/ModelBeautyPreviewTimeline.swift Pipeline/ModelBeautyRenderer.swift Camera/FocusExposureGeometry.swift \
    Pipeline/FaceSlimMesh.swift Pipeline/FaceShapeSafety.swift Pipeline/FacePoseModel.swift Pipeline/FaceTemplateModel.swift Pipeline/PajiThinFaceGeometry.swift Pipeline/PajiThinFaceRenderer.swift Pipeline/PajiHeadFrameScale.swift Pipeline/PajiHeadFrameGeometry.swift Pipeline/PajiHeadFrameRenderer.swift Pipeline/PajiColor13Renderer.swift Pipeline/PajiColor13Shaders.swift Pipeline/PajiColor13Schedule.swift \
    Storage/CaptureStore.swift Storage/PreferenceStore.swift; do
    cp "$PROJECT_ROOT/OKMoment/$source" "$TEST_ROOT/Sources/OKMoment/"
done
for test_file in StorageTests.swift PipelineTests.swift RecipeLibraryTests.swift ColorStyleTests.swift PersonalRecipeTests.swift PajiColor13Tests.swift ViewfinderBudgetTests.swift AutoAdjustmentTests.swift FocusExposureTests.swift FaceDetectionDecodeTests.swift FaceAlignmentModelTests.swift TouliangRasterTests.swift ModelBeautyRendererTests.swift ModelBeautyEnvironmentTests.swift FaceShapeSafetyTests.swift BeautyTemporalTests.swift FacePoseModelTests.swift FaceTemplateModelTests.swift PajiThinFaceGeometryTests.swift PajiThinFaceRendererTests.swift PajiHeadFrameScaleTests.swift PajiHeadFrameGeometryTests.swift PajiHeadFrameRendererTests.swift BeautyShapeIntegrationTests.swift; do
    cp "$PROJECT_ROOT/Tests/$test_file" "$TEST_ROOT/Tests/OKMomentTests/"
done
cp -R "$PROJECT_ROOT/OKMoment/Resources" "$TEST_ROOT/Sources/OKMoment/Resources"
# SwiftPM recursively treats the mlpackage's internal model as an independent
# resource. This suite tests shared image logic; the compiled model has its own test.
rm -rf "$TEST_ROOT/Sources/OKMoment/Resources/Models"
cp -R "$PROJECT_ROOT/Tests/Fixtures" "$TEST_ROOT/Tests/OKMomentTests/Fixtures"

export CLANG_MODULE_CACHE_PATH="$TEST_ROOT/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$TEST_ROOT/ModuleCache"
swift test --package-path "$TEST_ROOT" --scratch-path "$TEST_ROOT/.build" \
    --cache-path "$TEST_ROOT/.cache" --disable-sandbox "$@"
