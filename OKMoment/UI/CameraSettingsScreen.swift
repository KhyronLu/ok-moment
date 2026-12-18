#if canImport(UIKit)
import SwiftUI

/// Dedicated full-screen Darkroom Camera Settings page opened from the top-bar `•••` button,
/// replacing the transient popup dropdown menu with persistent switches, grouped optical sections,
/// and instant multi-toggle ergonomics across iPhone 18 Pro and iPhone Duo.
struct CameraSettingsScreen: View {
    let capture: CaptureModel
    @ObservedObject var poseDirector: PoseDirectorMonitor
    @ObservedObject var geminiSettings: GeminiSettingsModel

    @Binding var poseDirectorEnabled: Bool
    @Binding var smartLiveCover: Bool
    @Binding var aspectRatioRaw: String
    @Binding var showGrid: Bool
    @Binding var showHorizonLevel: Bool
    @Binding var showHistogram: Bool
    @Binding var autoAdjustEnabled: Bool
    @Binding var showFilmThumbnails: Bool
    @Binding var outerPreviewEnabled: Bool
    @Binding var automaticWaist: Bool

    let outerPreviewAvailable: Bool
    let hingeAvailable: Bool
    let recordCount: Int
    let onOpenAssistant: () -> Void
    let onOpenRoll: () -> Void
    let onClose: () -> Void

    private var selectedAspectRatio: CameraAspectRatio {
        CameraAspectRatio(rawValue: aspectRatioRaw) ?? .fourThree
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    intelligentCaptureSection
                    viewfinderOpticsSection
                    darkroomAndDeviceSection
                    quickNavigationSection
                    editorialFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 36)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
        }
        .background(CameraPalette.background.ignoresSafeArea())
        .foregroundStyle(CameraPalette.textPrimary)
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
    }

    // MARK: - Top Navigation Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("OK · DARKROOM SETTINGS")
                    .font(.system(size: 9.5, weight: .semibold).monospaced())
                    .tracking(1.5)
                    .foregroundStyle(CameraPalette.accent.opacity(0.88))

                Text("相机与取景设置")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(CameraPalette.textPrimary)
            }

            Spacer()

            Button {
                CameraHaptics.selection()
                onClose()
            } label: {
                Text("完成")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(CameraPalette.background)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(CameraPalette.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(TactileControlButtonStyle())
            .accessibilityLabel("完成并返回取景器")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(CameraPalette.background)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CameraPalette.hairline)
                .frame(height: 0.5)
        }
    }

    // MARK: - Section 1: AI Director & Live Photo

    private var intelligentCaptureSection: some View {
        settingsCard(eyebrow: "INTELLIGENT CAPTURE", title: "智能拍摄与实况") {
            settingsToggleRow(
                icon: poseDirectorEnabled ? "figure.stand.line.dotted.figure.stand" : "figure.stand",
                title: "AI 摆姿与抓拍引导",
                subtitle: "取景框极简姿态轮廓、全身俯拍机位纠偏与端侧样片姿态复刻（关闭时零功耗）",
                isOn: $poseDirectorEnabled
            )

            if poseDirectorEnabled {
                rowDivider(indented: true)
                settingsToggleRow(
                    icon: poseDirector.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash",
                    title: "后置自拍离线语音引导",
                    subtitle: "按被摄者左右方向普通话播报，适合三脚架单人后置自拍",
                    isOn: $poseDirector.voiceEnabled,
                    indented: true
                )

                rowDivider(indented: true)
                settingsToggleRow(
                    icon: poseDirector.autoShutterEnabled ? "bolt.circle.fill" : "camera.aperture",
                    title: "神态停稳自动抓拍",
                    subtitle: "对齐轮廓、睁眼且手未挡脸并停稳 2 拍后自动按下快门",
                    isOn: $poseDirector.autoShutterEnabled,
                    indented: true
                )
            }

            rowDivider()
            settingsToggleRow(
                icon: "sparkles.rectangle.stack",
                title: "智能实况优选封面",
                subtitle: "端侧 V2 眼神、防手部挡脸与动作定格点优选，自动避开闭眼帧并保护 12MP 原帧",
                isOn: $smartLiveCover
            )
        }
    }

    // MARK: - Section 2: Viewfinder & Framing Optics

    private var viewfinderOpticsSection: some View {
        settingsCard(eyebrow: "VIEWFINDER & OPTICS", title: "取景器与构图辅助") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    settingsIcon("aspectratio")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("取景画幅比例")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Text("也可在取景器左上角点按快捷循环切换")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CameraPalette.textSecondary)
                    }
                    Spacer()
                }

                HStack(spacing: 6) {
                    ForEach(CameraAspectRatio.allCases, id: \.rawValue) { ratio in
                        let active = selectedAspectRatio == ratio
                        Button {
                            aspectRatioRaw = ratio.rawValue
                            CameraHaptics.selection()
                        } label: {
                            Text(ratio.label)
                                .font(.system(size: 12, weight: active ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(active ? CameraPalette.background : CameraPalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(active ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
                                .overlay(
                                    Capsule().stroke(CameraPalette.bevelStroke, lineWidth: active ? 0 : 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 40)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            rowDivider()
            FramingSettings(reference: capture.framing, latest: capture.records.first, store: capture.store)

            rowDivider()
            settingsToggleRow(
                icon: "grid",
                title: "九宫格构图线",
                subtitle: "三分法光学细线，辅助人像、街拍与建筑水平构图",
                isOn: $showGrid
            )

            rowDivider()
            settingsToggleRow(
                icon: "level",
                title: "电子水平仪",
                subtitle: "陀螺仪实时倾角检测，水平归零时暖金对齐与轻震反馈",
                isOn: $showHorizonLevel
            )

            rowDivider()
            settingsToggleRow(
                icon: "chart.bar.xaxis",
                title: "实时直方图与高光归因",
                subtitle: "显示明度分布，自动区分「现场过曝 · 减 EV」与「胶片致白 · 降高光」",
                isOn: $showHistogram
            )

            rowDivider()
            settingsToggleRow(
                icon: "wand.and.rays",
                title: "环境自动调整建议",
                subtitle: "大光比或逆光场景下轻提示一键明暗补偿",
                isOn: $autoAdjustEnabled
            )
        }
    }

    // MARK: - Section 3: Darkroom & Dual-Screen Hardware

    private var darkroomAndDeviceSection: some View {
        settingsCard(eyebrow: "DARKROOM & DISPLAY", title: "暗房面板与设备联动") {
            settingsToggleRow(
                icon: "photo.on.rectangle",
                title: "胶片面板同景实时预览",
                subtitle: "展开胶片选择面板时实时渲染 8 款乳剂同景小图（关闭更省电）",
                isOn: $showFilmThumbnails
            )

            if outerPreviewAvailable {
                rowDivider()
                settingsToggleRow(
                    icon: outerPreviewEnabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle",
                    title: "折叠外屏实时镜像双显",
                    subtitle: "向外屏实时投射调色画面、快门倒计时与水平镜像摆姿轮廓",
                    isOn: $outerPreviewEnabled
                )
            }

            if hingeAvailable {
                rowDivider()
                settingsToggleRow(
                    icon: "rectangle.split.1x2",
                    title: "半折自动进入腰平取景",
                    subtitle: "折叠屏半折立于桌面时自动切换上下分屏腰平模式",
                    isOn: $automaticWaist
                )
            }
        }
    }

    // MARK: - Section 4: Quick Studio & Roll Navigation

    private var quickNavigationSection: some View {
        settingsCard(eyebrow: "STUDIO & ARCHIVE", title: "拍摄助手与暗房样片") {
            Button {
                CameraHaptics.selection()
                onClose()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    onOpenAssistant()
                }
            } label: {
                HStack(spacing: 12) {
                    settingsIcon("sparkles")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gemini AI 拍摄助手与密钥")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Text("本机 Keychain 存储自备 API Key，支持拍前构图教练与一句话调色")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CameraPalette.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    Text(geminiSettings.hasKey ? "已配置" : "去配置")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(geminiSettings.hasKey ? CameraPalette.accent : CameraPalette.textSecondary)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(geminiSettings.hasKey ? CameraPalette.accentSoft : CameraPalette.panel, in: Capsule())
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CameraPalette.textSecondary.opacity(0.7))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            rowDivider()

            Button {
                CameraHaptics.selection()
                onClose()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    onOpenRoll()
                }
            } label: {
                HStack(spacing: 12) {
                    settingsIcon("square.grid.2x2")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("打开本卷暗房样片夹")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Text("查看、多选管理与非破坏精修本机保留的原图与实况照片")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CameraPalette.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    Text("\(recordCount) 张")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CameraPalette.textSecondary)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(CameraPalette.panel, in: Capsule())
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CameraPalette.textSecondary.opacity(0.7))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Shared Building Blocks

    private var editorialFooter: some View {
        VStack(spacing: 4) {
            Text("OK MOMENT · NON-DESTRUCTIVE DARKROOM ENGINE")
                .font(.system(size: 9.5, weight: .semibold).monospaced())
                .tracking(1.3)
                .foregroundStyle(CameraPalette.textSecondary.opacity(0.75))
            Text("本地非破坏渲染 · 原始照片、配对实况 MOV 与拍摄配方快照始终保持不可变")
                .font(.system(size: 11))
                .foregroundStyle(CameraPalette.textSecondary.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private func settingsCard<Content: View>(
        eyebrow: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CameraPalette.textPrimary.opacity(0.92))
                Text(eyebrow)
                    .font(.system(size: 9.5, weight: .semibold).monospaced())
                    .tracking(1.2)
                    .foregroundStyle(CameraPalette.textSecondary.opacity(0.72))
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(CameraPalette.bevelStroke, lineWidth: 0.6)
            )
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: poseDirectorEnabled)
    }

    private func settingsToggleRow(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        indented: Bool = false
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                settingsIcon(icon, subtle: indented)
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: indented ? 13.5 : 14.5, weight: .medium))
                        .foregroundStyle(CameraPalette.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(CameraPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.leading, indented ? 34 : 14)
        .padding(.trailing, 14)
        .padding(.vertical, 12.5)
    }

    private func settingsIcon(_ systemName: String, subtle: Bool = false) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(subtle ? CameraPalette.panel.opacity(0.75) : CameraPalette.panel)
                .frame(width: 28, height: 28)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                )
            Image(systemName: systemName)
                .font(.system(size: subtle ? 12 : 13, weight: .semibold))
                .foregroundStyle(CameraPalette.accent)
        }
    }

    private func rowDivider(indented: Bool = false) -> some View {
        Rectangle()
            .fill(CameraPalette.hairline)
            .frame(height: 0.5)
            .padding(.leading, indented ? 74 : 54)
    }
}
#endif
