import SwiftUI

enum CameraAdjustmentSection: String, CaseIterable {
    case filters = "滤镜"
    case color = "调色"
    case beauty = "美颜"
}

private enum CameraBeautyControl: String, CaseIterable {
    case slimFace = "瘦脸"
    case smooth = "磨皮"
    case brighten = "透亮"
}

/// An overlay inside the existing viewfinder, with a single active parameter.
struct CameraAdjustmentBar: View {
    @ObservedObject var model: CaptureModel
    @Binding var section: CameraAdjustmentSection
    let cancel: () -> Void
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selectionMotion
    @State private var color: PajiAdjustment = .exposure
    @State private var beauty: CameraBeautyControl = .slimFace

    var body: some View {
        CameraGlassGroup { controls }
            .sensoryFeedback(.selection, trigger: section.rawValue + ":" + selectedID)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: cancel) {
                    Text("取消").frame(width: 44, height: 44)
                        .cameraGlass(in: Capsule()).contentShape(Capsule())
                }
                Spacer(minLength: 4)
                HStack(spacing: 18) {
                    ForEach(CameraAdjustmentSection.allCases, id: \.self) { item in
                        Button { section = item } label: {
                            Text(item.rawValue)
                                .foregroundStyle(CameraChrome.ink.opacity(section == item ? 1 : 0.48))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    if section == item {
                                        Capsule().fill(CameraChrome.ink).frame(width: 25, height: 1.5)
                                            .matchedGeometryEffect(id: "section", in: selectionMotion)
                                            .padding(.bottom, 5)
                                    }
                                }
                        }.accessibilityAddTraits(section == item ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 13)
                .cameraGlass(in: Capsule(), interactive: false)
                Spacer(minLength: 4)
                Button(action: finish) {
                    Text("完成").frame(width: 44, height: 44)
                        .cameraGlass(in: Capsule(), emphasized: true).contentShape(Capsule())
                }
            }
            .font(.system(size: 13))
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .disabled(model.busy)

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(parameterTitle)
                    Spacer()
                    Text(displayValue).monospacedDigit()
                    if section != .filters {
                        Button("复位", action: resetParameter)
                            .foregroundStyle(CameraChrome.ink.opacity(0.55))
                            .accessibilityLabel("复位\(parameterTitle)")
                    }
                }
                .font(.system(size: 12))
                .frame(height: 26)

                CameraFineSlider(value: parameter, neutral: section == .color ? color.neutral : nil,
                                 title: parameterTitle, displayValue: displayValue)
                    .disabled(model.busy || (section == .filters && model.selectedRecipe.isOriginal))
            }
            .id(section.rawValue + ":" + parameterTitle)
            .transition(.opacity)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) { choices }
                        .animation(selectionAnimation, value: selectedID)
                }
                .onAppear { proxy.scrollTo(selectedID, anchor: .center) }
                .onChange(of: selectedID) { _, _ in
                    withAnimation(selectionAnimation) { proxy.scrollTo(selectedID, anchor: .center) }
                }
            }
            .id(section)
            .transition(.opacity)
            .frame(height: 44)
            .disabled(model.busy)
        }
        .animation(selectionAnimation, value: section)
        .animation(selectionAnimation, value: color)
        .animation(selectionAnimation, value: beauty)
        .foregroundStyle(CameraChrome.ink)
        .buttonStyle(CameraPressStyle())
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.12), .black.opacity(0.36)],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var choices: some View {
        switch section {
        case .filters:
            ForEach(model.recipes) { recipe in
                chip(recipe.name, selected: model.selectedRecipe.id == recipe.id) { model.select(recipe) }
                    .id(recipe.id)
                    .accessibilityLabel("\(recipe.name)配方")
            }
        case .color:
            ForEach(PajiAdjustment.allCases, id: \.rawValue) { field in
                chip(field.label, selected: color == field) { color = field }.id(field.rawValue)
            }
        case .beauty:
            ForEach(CameraBeautyControl.allCases, id: \.self) { field in
                chip(field.rawValue, selected: beauty == field) { beauty = field }.id(field.rawValue)
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12))
                .foregroundStyle(CameraChrome.ink.opacity(selected ? 1 : 0.56))
                .padding(.horizontal, 13).frame(height: 30)
                .cameraGlass(in: Capsule(), emphasized: selected)
                .overlay(Capsule().strokeBorder(CameraChrome.ink.opacity(selected ? 0.7 : 0.12), lineWidth: 0.5))
                .frame(height: 44)
                .contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var selectedID: String {
        switch section {
        case .filters: return model.selectedRecipe.id
        case .color: return color.rawValue
        case .beauty: return beauty.rawValue
        }
    }

    private var parameterTitle: String {
        switch section {
        case .filters: return "强度"
        case .color: return color.label
        case .beauty: return beauty.rawValue
        }
    }

    private var parameter: Binding<Float> {
        Binding(get: {
            switch section {
            case .filters: return model.selectedRecipe.isOriginal ? 0 : model.stack.recipeStrength
            case .color: return model.stack.tweaks["paji13." + color.rawValue] ?? color.neutral
            case .beauty:
                switch beauty {
                case .slimFace: return model.stack.beauty.slimFace
                case .smooth: return model.stack.beauty.smooth
                case .brighten: return model.stack.beauty.brighten
                }
            }
        }, set: { value in
            switch section {
            case .filters: model.setStrength(value)
            case .color: model.setPajiAdjustment(color, value)
            case .beauty:
                switch beauty {
                case .slimFace: model.setSlimFace(value)
                case .smooth: model.setSmooth(value)
                case .brighten: model.setBrighten(value)
                }
            }
        })
    }

    private var displayValue: String {
        if section == .color, color == .exposure {
            return String(format: "%+.1f", (parameter.wrappedValue - 0.5)*4)
        }
        let value = Int((section == .color && !color.isSpatial
                         ? parameter.wrappedValue*200-100 : parameter.wrappedValue*100).rounded())
        return value > 0 && section == .color && !color.isSpatial ? "+\(value)" : "\(value)"
    }

    private func resetParameter() { parameter.wrappedValue = section == .color ? color.neutral : 0 }

    private var selectionAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.2) }
}

enum CameraChrome {
    static let background = Color(red: 0.043, green: 0.039, blue: 0.031)
    static let ink = Color(red: 0.94, green: 0.915, blue: 0.865)
}

/// Plain and glass controls share a visible response over their full touch area.
struct CameraPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A shared container lets adjacent controls participate in native glass rendering.
struct CameraGlassGroup<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 4) { content }
        } else { content }
    }
}

private struct CameraGlassSurface<Surface: InsettableShape>: ViewModifier {
    let shape: Surface
    let emphasized: Bool
    let interactive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(CameraChrome.ink.opacity(emphasized ? 0.16 : 0.025))
                .interactive(interactive), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(CameraChrome.ink.opacity(emphasized ? 0.5 : 0.15), lineWidth: 0.5))
        }
    }
}

extension View {
    func cameraGlass<Surface: InsettableShape>(in shape: Surface, emphasized: Bool = false,
                                              interactive: Bool = true) -> some View {
        modifier(CameraGlassSurface(shape: shape, emphasized: emphasized, interactive: interactive))
    }
}

struct CameraFineSlider: View {
    @Binding var value: Float
    let neutral: Float?
    let title: String
    let displayValue: String

    var body: some View {
        GeometryReader { geometry in
            let travel = max(1, geometry.size.width-14)
            let position = CGFloat(min(1, max(0, value)))*travel+7
            ZStack(alignment: .leading) {
                Rectangle().fill(CameraChrome.ink.opacity(0.28)).frame(height: 1)
                if let neutral {
                    Rectangle().fill(CameraChrome.ink.opacity(0.75)).frame(width: 1, height: 7)
                        .offset(x: CGFloat(neutral)*travel+7)
                } else {
                    Rectangle().fill(CameraChrome.ink.opacity(0.9)).frame(width: position, height: 1)
                }
                Circle().fill(CameraChrome.ink).frame(width: 14, height: 14)
                    .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
                    .offset(x: position-7)
            }
            .frame(height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                value = Float(min(1, max(0, (event.location.x-7)/travel)))
            })
        }
        .frame(height: 36)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(displayValue)
        .accessibilityIdentifier("camera.parameterSlider")
        .accessibilityAdjustableAction { direction in
            value = min(1, max(0, value + (direction == .increment ? 0.01 : -0.01)))
        }
    }
}
