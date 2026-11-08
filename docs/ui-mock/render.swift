// Standalone static design boards. No camera, storage, Photos, or app dependencies.
// Run: swiftc -parse-as-library docs/ui-mock/render.swift -o /tmp/ok-moment-ui-mock && /tmp/ok-moment-ui-mock docs/ui-mock
import AppKit
import SwiftUI

private let ink = Color(red: 0.055, green: 0.059, blue: 0.063)
private let panel = Color(red: 0.11, green: 0.12, blue: 0.12)
private let cream = Color(red: 0.94, green: 0.87, blue: 0.69)
private let muted = Color.white.opacity(0.48)

// Deliberately illustrated placeholder, consistent with the app's bundled SampleScene.
struct StillLife: View {
    var body: some View {
        Canvas { c, size in
            c.scaleBy(x: size.width / 390, y: size.height / 844)
            func rect(_ r: CGRect, _ color: Color, radius: CGFloat = 0) {
                c.fill(Path(roundedRect: r, cornerRadius: radius), with: .color(color))
            }
            func ellipse(_ r: CGRect, _ color: Color) { c.fill(Path(ellipseIn: r), with: .color(color)) }
            rect(CGRect(x: 0, y: 0, width: 390, height: 844), Color(red: 0.72, green: 0.70, blue: 0.60))
            c.fill(Path(CGRect(x: 0, y: 0, width: 390, height: 620)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.86, green: 0.83, blue: 0.71), Color(red: 0.55, green: 0.59, blue: 0.50)]),
                startPoint: .zero, endPoint: CGPoint(x: 390, y: 600)))
            rect(CGRect(x: 27, y: 80, width: 230, height: 360), Color(red: 0.40, green: 0.49, blue: 0.45), radius: 5)
            rect(CGRect(x: 36, y: 89, width: 212, height: 341), Color(red: 0.65, green: 0.74, blue: 0.69), radius: 2)
            ellipse(CGRect(x: 82, y: 200, width: 150, height: 260), Color(red: 0.51, green: 0.63, blue: 0.53).opacity(0.5))
            ellipse(CGRect(x: -25, y: 290, width: 160, height: 150), Color(red: 0.42, green: 0.57, blue: 0.44).opacity(0.45))
            rect(CGRect(x: 137, y: 89, width: 10, height: 341), Color(red: 0.84, green: 0.82, blue: 0.69))
            rect(CGRect(x: 36, y: 259, width: 212, height: 9), Color(red: 0.84, green: 0.82, blue: 0.69))
            rect(CGRect(x: 18, y: 430, width: 249, height: 12), Color(red: 0.88, green: 0.85, blue: 0.72), radius: 2)
            rect(CGRect(x: 0, y: 557, width: 390, height: 287), Color(red: 0.55, green: 0.39, blue: 0.27))
            for y in stride(from: 580, to: 844, by: 46) {
                rect(CGRect(x: 0, y: y, width: 390, height: 1), .black.opacity(0.07))
            }
            var light = Path(); light.move(to: CGPoint(x: 10, y: 442)); light.addLine(to: CGPoint(x: 135, y: 442)); light.addLine(to: CGPoint(x: 360, y: 740)); light.addLine(to: CGPoint(x: 230, y: 740)); light.closeSubpath()
            c.fill(light, with: .color(Color(red: 1, green: 0.90, blue: 0.65).opacity(0.15)))
            ellipse(CGRect(x: 67, y: 594, width: 180, height: 20), .black.opacity(0.16))
            ellipse(CGRect(x: 66, y: 580, width: 156, height: 24), Color(red: 0.79, green: 0.74, blue: 0.61))
            ellipse(CGRect(x: 170, y: 519, width: 43, height: 56), Color(red: 0.90, green: 0.85, blue: 0.71))
            ellipse(CGRect(x: 179, y: 528, width: 23, height: 36), Color(red: 0.56, green: 0.43, blue: 0.31))
            rect(CGRect(x: 91, y: 509, width: 93, height: 79), Color(red: 0.93, green: 0.88, blue: 0.75), radius: 19)
            ellipse(CGRect(x: 91, y: 498, width: 93, height: 29), Color(red: 0.98, green: 0.93, blue: 0.80))
            ellipse(CGRect(x: 99, y: 504, width: 77, height: 18), Color(red: 0.24, green: 0.19, blue: 0.14))
            ellipse(CGRect(x: 108, y: 507, width: 52, height: 10), Color(red: 0.52, green: 0.37, blue: 0.22))
            ellipse(CGRect(x: 274, y: 571, width: 86, height: 15), .black.opacity(0.16))
            var stem = Path(); stem.move(to: CGPoint(x: 310, y: 515)); stem.addQuadCurve(to: CGPoint(x: 278, y: 300), control: CGPoint(x: 316, y: 380))
            c.stroke(stem, with: .color(Color(red: 0.29, green: 0.37, blue: 0.24)), lineWidth: 3)
            for (x, y, angle) in [(270.0, 326.0, -0.4), (306, 364, 0.45), (277, 399, -0.35), (307, 439, 0.4)] {
                var leaf = c; leaf.translateBy(x: x, y: y); leaf.rotate(by: .radians(angle))
                leaf.fill(Path(ellipseIn: CGRect(x: -26, y: -10, width: 52, height: 20)), with: .color(Color(red: 0.30, green: 0.43, blue: 0.28)))
            }
            rect(CGRect(x: 278, y: 496, width: 63, height: 80), Color(red: 0.66, green: 0.42, blue: 0.30), radius: 17)
            ellipse(CGRect(x: 284, y: 490, width: 51, height: 17), Color(red: 0.47, green: 0.31, blue: 0.23))
        }.clipped()
    }
}

struct StatusBar: View {
    var body: some View {
        HStack {
            Text("9:41").font(.system(size: 15, weight: .semibold))
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "cellularbars"); Image(systemName: "wifi"); Image(systemName: "battery.100percent")
            }.font(.system(size: 12, weight: .semibold))
        }.padding(.horizontal, 28).frame(height: 59)
    }
}

struct HomeBar: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.85)).frame(width: 134, height: 5).frame(height: 34).frame(maxWidth: .infinity)
    }
}

struct Capsules: View {
    var body: some View {
        HStack(spacing: 8) {
            ForEach(["日杂", "冷青", "暖胶片"], id: \.self) { name in
                Text(name).font(.system(size: 15, weight: name == "日杂" ? .semibold : .regular))
                    .foregroundStyle(name == "日杂" ? ink : .white.opacity(0.75))
                    .frame(width: name == "暖胶片" ? 100 : 88, height: 44)
                    .background(name == "日杂" ? cream : .white.opacity(0.07), in: Capsule())
            }
        }
    }
}

struct CameraMock: View {
    var body: some View {
        ZStack {
            StillLife()
            LinearGradient(colors: [.black.opacity(0.34), .clear, .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 0) {
                StatusBar()
                Text("OK MOMENT").font(.system(size: 11, weight: .medium, design: .monospaced)).tracking(3).padding(.top, 5)
                Spacer()
                VStack(spacing: 23) {
                    Capsules()
                    HStack {
                        StillLife().frame(width: 46, height: 46 * 844 / 390).frame(height: 52).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.4), lineWidth: 1))
                        Spacer()
                        ZStack {
                            Circle().stroke(.white.opacity(0.92), lineWidth: 2).frame(width: 80, height: 80)
                            Circle().fill(.white).frame(width: 66, height: 66)
                        }
                        Spacer()
                        Image(systemName: "gearshape").font(.system(size: 23, weight: .regular)).frame(width: 46, height: 52)
                    }.padding(.horizontal, 23)
                }.padding(.top, 18).padding(.bottom, 19).frame(maxWidth: .infinity)
                    .background(ink.opacity(0.84), in: RoundedRectangle(cornerRadius: 30))
                    .overlay(RoundedRectangle(cornerRadius: 30).stroke(.white.opacity(0.07), lineWidth: 1))
                    .padding(.horizontal, 14)
                HomeBar()
            }
        }
    }
}

struct StaticSlider: View {
    let title: String
    let value: String
    let amount: CGFloat
    var body: some View {
        HStack(spacing: 18) {
            Text(title).font(.system(size: 14)).frame(width: 30, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14)).frame(height: 3)
                    Capsule().fill(cream).frame(width: g.size.width * amount, height: 3)
                    Circle().fill(cream).frame(width: 17, height: 17).offset(x: (g.size.width - 17) * amount)
                }.frame(height: 42)
            }.frame(height: 42)
            Text(value).font(.system(size: 12, design: .monospaced)).foregroundStyle(muted).frame(width: 29, alignment: .trailing)
        }
    }
}

struct ReviewMock: View {
    var body: some View {
        VStack(spacing: 0) {
            StatusBar()
            HStack {
                Image(systemName: "trash").font(.system(size: 19)).frame(width: 44, height: 44)
                Spacer()
                Text("日杂").font(.system(size: 16, weight: .medium))
                Spacer()
                Text("完成").font(.system(size: 15, weight: .semibold)).foregroundStyle(cream).frame(width: 44, height: 44)
            }.padding(.horizontal, 16)
            StillLife().frame(width: 368 * 390 / 844, height: 368)
                .frame(width: 346, height: 368).background(.black).padding(.top, 10)
            HStack {
                Text("参数可回改 · 原图保留").font(.system(size: 11)).foregroundStyle(muted)
                Spacer()
                Image(systemName: "checkmark").font(.system(size: 10))
                Text("已保存").font(.system(size: 11))
            }.foregroundStyle(muted).padding(.top, 13).padding(.bottom, 10)
                .padding(.horizontal, 24)
            VStack(spacing: 1) {
                StaticSlider(title: "强度", value: "65%", amount: 0.65)
                StaticSlider(title: "色温", value: "+12", amount: 0.56)
                StaticSlider(title: "颗粒", value: "08", amount: 0.08)
                StaticSlider(title: "褪色", value: "15", amount: 0.15)
            }.padding(.horizontal, 24)
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 12))
                Text("恢复拍摄时参数").font(.system(size: 13))
            }.foregroundStyle(.white.opacity(0.65)).frame(height: 42)
            Text("导出到相册").font(.system(size: 16, weight: .semibold)).foregroundStyle(ink)
                .frame(maxWidth: .infinity).frame(height: 50).background(cream, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 24).padding(.top, 3)
            Spacer(minLength: 0)
            HomeBar()
        }.background(ink)
    }
}

struct PreferencesMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StatusBar()
            HStack {
                Text("我的拍照偏好").font(.system(size: 20, weight: .semibold))
                Spacer()
                Text("完成").font(.system(size: 15, weight: .semibold)).foregroundStyle(cream).frame(height: 44)
            }.padding(.horizontal, 24).padding(.top, 8)
            Text("下次打开，还是你喜欢的样子。")
                .font(.system(size: 13)).foregroundStyle(muted).padding(.horizontal, 24).padding(.top, 10)
            VStack(alignment: .leading, spacing: 18) {
                Text("常用相机").font(.system(size: 14, weight: .medium))
                Capsules()
                Text("自动记住上次选用的相机").font(.system(size: 12)).foregroundStyle(muted)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(panel, in: RoundedRectangle(cornerRadius: 20)).padding(.horizontal, 20).padding(.top, 34)
            HStack {
                Image(systemName: "slider.horizontal.3").font(.system(size: 18)).foregroundStyle(cream).frame(width: 24)
                Text("我的美颜").font(.system(size: 15))
                Spacer()
                Text("跟随相机").font(.system(size: 12)).foregroundStyle(muted)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
            }.padding(.horizontal, 18).frame(height: 66)
                .background(panel, in: RoundedRectangle(cornerRadius: 20)).padding(.horizontal, 20).padding(.top, 14)
            Text("只影响之后的拍摄").font(.system(size: 12)).foregroundStyle(muted).padding(.leading, 38).padding(.top, 12)
            Spacer()
            VStack(spacing: 13) {
                Text("清空偏好").font(.system(size: 14)).foregroundStyle(Color(red: 0.94, green: 0.58, blue: 0.53)).frame(height: 44)
                Text("已拍照片与参数不受影响").font(.system(size: 12)).foregroundStyle(muted)
            }.frame(maxWidth: .infinity).padding(.bottom, 32)
            HomeBar()
        }.background(ink)
    }
}

struct DeleteMock: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            ReviewMock()
            Color.black.opacity(0.64)
            VStack(spacing: 8) {
                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        Text("删除这张照片？").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        Text("将删除 App 内的原图和参数，无法恢复。\n已导出到系统相册的照片会保留。")
                            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).lineSpacing(4)
                    }.padding(.vertical, 24)
                    Divider().overlay(.white.opacity(0.05))
                    Text("删除本机记录").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.40, blue: 0.37)).frame(height: 56)
                }.frame(maxWidth: .infinity).background(panel, in: RoundedRectangle(cornerRadius: 22))
                Text("取消").font(.system(size: 17, weight: .semibold)).foregroundStyle(cream)
                    .frame(maxWidth: .infinity).frame(height: 56).background(panel, in: RoundedRectangle(cornerRadius: 22))
            }.padding(.horizontal, 14).padding(.bottom, 34)
        }
    }
}

@main struct ExportMocks {
    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "docs/ui-mock", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let views: [(String, AnyView)] = [
            ("01-camera", AnyView(CameraMock())), ("02-review", AnyView(ReviewMock())),
            ("03-preferences", AnyView(PreferencesMock())), ("04-delete-confirmation", AnyView(DeleteMock()))
        ]
        for (name, view) in views {
            let renderer = ImageRenderer(content: view.frame(width: 390, height: 844)
                .foregroundStyle(.white).environment(\.colorScheme, .dark))
            renderer.scale = 3
            guard let cg = renderer.cgImage else { fatalError("Rendering failed: \(name)") }
            let bitmap = NSBitmapImageRep(cgImage: cg)
            try bitmap.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name + ".png"))
            print("Exported \(name).png (\(cg.width) × \(cg.height))")
        }
        let titles = ["取景 · 打开就拍", "回看 · 参数可回改", "偏好 · 默认折叠", "删除 · 明确确认"]
        let overview = VStack(alignment: .leading, spacing: 22) {
            Text("OK MOMENT / 界面示意").font(.system(size: 24, weight: .medium))
            Text("固定插画占位 · 390 × 844 pt · 静态设计，尚未接入 App")
                .font(.system(size: 14)).foregroundStyle(muted)
            HStack(alignment: .top, spacing: 24) {
                ForEach(0..<views.count, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 14) {
                        views[i].1.frame(width: 390, height: 844).scaleEffect(0.72)
                            .frame(width: 280.8, height: 607.68).clipped()
                        Text(titles[i]).font(.system(size: 15, weight: .medium))
                    }
                }
            }
        }.padding(30).foregroundStyle(.white).background(ink).environment(\.colorScheme, .dark)
        let overviewRenderer = ImageRenderer(content: overview)
        overviewRenderer.scale = 2
        guard let cg = overviewRenderer.cgImage else { fatalError("Overview rendering failed") }
        try NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
            .write(to: root.appendingPathComponent("00-overview.png"))
    }
}
