import Foundation
#if canImport(UIKit)
import CoreImage
import CoreVideo
import UIKit
#endif

enum GeminiModelOption: String, CaseIterable, Identifiable, Codable, Sendable {
    case flashLiteLatest = "gemini-flash-lite-latest"
    case flash31Lite = "gemini-3.1-flash-lite"
    case flashLatest = "gemini-flash-latest"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .flashLiteLatest: return "Flash Lite（极速推荐）"
        case .flash31Lite: return "Gemini 3.1 Flash Lite"
        case .flashLatest: return "Gemini Flash（精细）"
        }
    }

    var shortLabel: String {
        switch self {
        case .flashLiteLatest: return "Flash Lite"
        case .flash31Lite: return "3.1 Lite"
        case .flashLatest: return "Flash"
        }
    }
}

/// Structured non-destructive film look suggested by Gemini.
/// Maps `Intent -> EditStack.delta` without ever altering original pixels.
struct GeminiLookSuggestion: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let rationale: String
    let recipeId: String
    let recipeStrength: Float
    let warmth: Float
    let grain: Float
    let fade: Float
    /// UI-scale values: -100...100 for color fields, 0...100 for sharpness/clarity.
    let pajiUI: [PajiAdjustment: Float]

    init(id: UUID = UUID(), title: String, rationale: String, recipeId: String,
         recipeStrength: Float, warmth: Float, grain: Float, fade: Float,
         pajiUI: [PajiAdjustment: Float]) {
        self.id = id
        self.title = title
        self.rationale = rationale
        self.recipeId = recipeId
        self.recipeStrength = Self.clamp(recipeStrength, 0, 1)
        self.warmth = Self.clamp(warmth, -1, 1)
        self.grain = Self.clamp(grain, 0, 1)
        self.fade = Self.clamp(fade, 0, 1)
        var cleaned: [PajiAdjustment: Float] = [:]
        for (field, raw) in pajiUI where raw.isFinite {
            let value = field.isSpatial ? Self.clamp(raw, 0, 100) : Self.clamp(raw, -100, 100)
            if abs(value) >= 1 { cleaned[field] = value.rounded() }
        }
        self.pajiUI = cleaned
    }

    /// Builds a new EditStack for live shooting (may switch recipe while preserving cropAspect and beauty).
    func applyingForLive(to base: EditStack, recipes: [CameraRecipe]) -> (recipe: CameraRecipe, stack: EditStack)? {
        guard let targetRecipe = recipes.first(where: { $0.id == recipeId }) else { return nil }
        var next = EditStack(recipeId: targetRecipe.id, recipeStrength: recipeStrength, beauty: base.beauty)
        if let aspect = base.tweaks["cropAspect"] { next.tweaks["cropAspect"] = aspect }
        applyTweaks(into: &next)
        return (targetRecipe, next)
    }

    /// Builds a new EditStack for an already-captured roll photo while strictly keeping
    /// its capture-time `recipeSnapshot` and `recipeId` immutable.
    func applyingForRoll(to base: EditStack) -> EditStack {
        var next = EditStack(recipeId: base.recipeId, recipeStrength: recipeStrength, beauty: base.beauty)
        if let aspect = base.tweaks["cropAspect"] { next.tweaks["cropAspect"] = aspect }
        applyTweaks(into: &next)
        return next
    }

    var summaryChips: [String] {
        var chips: [String] = ["强度 \(Int((recipeStrength * 100).rounded()))%"]
        if abs(warmth) >= 0.04 { chips.append("色温 \(warmth > 0 ? "+" : "")\(Int((warmth * 100).rounded()))") }
        if grain >= 0.04 { chips.append("颗粒 \(Int((grain * 100).rounded()))%") }
        if fade >= 0.04 { chips.append("褪色 \(Int((fade * 100).rounded()))%") }
        let sorted = pajiUI.sorted { abs($0.value) > abs($1.value) }.prefix(3)
        for (field, val) in sorted {
            let n = Int(val.rounded())
            chips.append("\(field.label) \(n > 0 && !field.isSpatial ? "+\(n)" : "\(n)")")
        }
        return chips
    }

    private func applyTweaks(into stack: inout EditStack) {
        if abs(warmth) >= 0.005 { stack.tweaks["warmth"] = warmth }
        if grain >= 0.005 { stack.tweaks["grain"] = grain }
        if fade >= 0.005 { stack.tweaks["fade"] = fade }
        for (field, uiValue) in pajiUI {
            let normalized = field.isSpatial ? (uiValue / 100) : ((uiValue + 100) / 200)
            stack.tweaks["paji13." + field.rawValue] = Self.clamp(normalized, 0, 1)
        }
    }

    private static func clamp(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
        value.isFinite ? min(upper, max(lower, value)) : lower
    }
}

struct GeminiCoachResult: Equatable, Sendable {
    let moodTitle: String
    let framingTip: String
    let lightingNote: String
    let suggestedFocal: String?
    let suggestedEV: Float?
    let recommendedLook: GeminiLookSuggestion?
}

enum GeminiAdvisorError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidImage
    case invalidEndpoint
    case httpError(Int, String)
    case emptyResponse
    case malformedJSON(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "请先在上方填写你的 Gemini API Key（仅安全保存在本机钥匙串）。"
        case .invalidImage: return "暂时无法读取当前画面，请稍后重试。"
        case .invalidEndpoint: return "API 地址无效。"
        case .httpError(let code, let detail):
            if code == 401 || code == 403 { return "API Key 权限无效或未开通（HTTP \(code)），请核对 Key。" }
            if code == 429 { return "请求触发免费额度频率限制（HTTP 429），稍等片刻再试。" }
            return "Gemini 请求失败（HTTP \(code)）：\(detail)"
        case .emptyResponse: return "Gemini 返回内容为空，请重试。"
        case .malformedJSON(let detail): return "无法解析 AI 调色建议（\(detail)），请重试。"
        }
    }
}

/// Pure, cross-platform parser & endpoint builder so all parsing/clamping logic
/// is verified in macOS core tests as well as iOS Simulator tests.
enum GeminiResponseParser {
    static func endpointURL(model: GeminiModelOption) -> URL? {
        URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model.rawValue):generateContent")
    }

    static func stripCodeFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let newline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newline)...])
            }
            if text.hasSuffix("```") {
                text = String(text.dropLast(3))
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseCoach(jsonText: String, recipes: [CameraRecipe], fallbackRecipeID: String) throws -> GeminiCoachResult {
        let cleaned = stripCodeFences(jsonText)
        guard let data = cleaned.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GeminiAdvisorError.malformedJSON("非有效 JSON")
        }
        let moodTitle = nonEmpty(object["moodTitle"] as? String) ?? "现场拍摄建议"
        let framingTip = nonEmpty(object["framingTip"] as? String) ?? "尝试贴近主体并保持地平线平直，突出主体层次。"
        let lightingNote = nonEmpty(object["lightingNote"] as? String) ?? "注意高光与暗部平衡，可轻滑调整曝光补偿。"
        let focal = nonEmpty(object["suggestedFocal"] as? String)
        let ev = floatValue(object["suggestedEV"]).map { min(2, max(-2, $0)) }
        let look = (object["recommendedLook"] as? [String: Any]).flatMap {
            parseLook(dict: $0, recipes: recipes, fallbackRecipeID: fallbackRecipeID)
        }
        return GeminiCoachResult(
            moodTitle: moodTitle,
            framingTip: framingTip,
            lightingNote: lightingNote,
            suggestedFocal: focal,
            suggestedEV: ev,
            recommendedLook: look
        )
    }

    static func parseLooks(jsonText: String, recipes: [CameraRecipe], fallbackRecipeID: String) throws -> [GeminiLookSuggestion] {
        let cleaned = stripCodeFences(jsonText)
        guard let data = cleaned.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) else {
            throw GeminiAdvisorError.malformedJSON("非有效 JSON")
        }
        let array: [[String: Any]]
        if let dict = raw as? [String: Any], let looks = dict["looks"] as? [[String: Any]] {
            array = looks
        } else if let direct = raw as? [[String: Any]] {
            array = direct
        } else if let single = raw as? [String: Any], single["title"] != nil || single["recipeId"] != nil {
            array = [single]
        } else {
            throw GeminiAdvisorError.malformedJSON("缺少 looks 数组")
        }
        let parsed = array.compactMap { parseLook(dict: $0, recipes: recipes, fallbackRecipeID: fallbackRecipeID) }
        guard !parsed.isEmpty else { throw GeminiAdvisorError.malformedJSON("无可用方案") }
        return Array(parsed.prefix(3))
    }

    private static func parseLook(dict: [String: Any], recipes: [CameraRecipe], fallbackRecipeID: String) -> GeminiLookSuggestion? {
        let validIDs = Set(recipes.map(\.id))
        let requested = (dict["recipeId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedID: String
        if validIDs.contains(requested) {
            resolvedID = requested
        } else if validIDs.contains(fallbackRecipeID) {
            resolvedID = fallbackRecipeID
        } else if let first = recipes.first?.id {
            resolvedID = first
        } else {
            return nil
        }

        let title = nonEmpty(dict["title"] as? String) ?? "胶片推荐方案"
        let rationale = nonEmpty(dict["rationale"] as? String) ?? "平衡明暗反差与胶片质感"
        let strength = floatValue(dict["recipeStrength"]) ?? 0.85
        let warmth = floatValue(dict["warmth"]) ?? 0
        let grain = floatValue(dict["grain"]) ?? 0
        let fade = floatValue(dict["fade"]) ?? 0

        var pajiUI: [PajiAdjustment: Float] = [:]
        if let adjustments = dict["paji13"] as? [String: Any] {
            for field in PajiAdjustment.allCases {
                if let val = floatValue(adjustments[field.rawValue]) {
                    pajiUI[field] = val
                }
            }
        }
        return GeminiLookSuggestion(
            title: title,
            rationale: rationale,
            recipeId: resolvedID,
            recipeStrength: strength,
            warmth: warmth,
            grain: grain,
            fade: fade,
            pajiUI: pajiUI
        )
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func floatValue(_ any: Any?) -> Float? {
        if let number = any as? NSNumber {
            let value = number.floatValue
            return value.isFinite ? value : nil
        }
        if let text = any as? String, let value = Float(text.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite {
            return value
        }
        return nil
    }
}

#if canImport(UIKit)
/// Multimodal Gemini client using lightweight URLSession (zero third-party SDKs).
/// Always downscales images to <= 640px JPEG off-main-thread before sending.
enum GeminiFilmAdvisor {
    static let quickColorPrompts: [String] = [
        "阴天东京胶片，通透青灰",
        "日落暖调电影，压低高光",
        "清透日系人像，柔和暗部",
        "理光高反差街头质感"
    ]

    static func prepareJPEG(from image: UIImage, maxDimension: CGFloat = 640) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.72)
    }

    static func prepareJPEG(from pixelBuffer: CVPixelBuffer, maxDimension: CGFloat = 640) -> Data? {
        let ci = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ci.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(extent.width, extent.height))
        let scaled = scale < 1 ? ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : ci
        guard let cg = ImagePipeline.shared.context.createCGImage(
            scaled, from: scaled.extent, format: .RGBA8, colorSpace: ImagePipeline.shared.colorSpace
        ) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.72)
    }

    static func analyzeForCoaching(
        jpegData: Data,
        recipes: [CameraRecipe],
        currentRecipe: CameraRecipe,
        availableFocals: [String],
        apiKey: String,
        model: GeminiModelOption
    ) async throws -> GeminiCoachResult {
        let recipeList = recipes.map { "- \($0.id): \($0.name)" }.joined(separator: "\n")
        let focals = availableFocals.isEmpty ? "0.5x, 1x, 35mm, 50mm, 2x" : availableFocals.joined(separator: ", ")
        let prompt = """
        你是 OK Moment 胶片相机的拍前构图与胶片审美教练。请分析这张实时取景画面，给出克制、专业、可立即执行的中文拍摄建议，并从以下可用胶片配方中选择最契合当前光线与氛围的一款（可带轻度非破坏参数微调）：

        可用配方（recipeId 必须精确取自左侧 ID）：
        \(recipeList)

        当前选用配方：\(currentRecipe.id)（\(currentRecipe.name)）
        设备可用焦段：\(focals)

        严格只输出一个 JSON 对象，不要输出任何额外文字或解释：
        {
          "moodTitle": "4到8字中文画面氛围标题",
          "framingTip": "35字以内，具体构图/机位/焦段建议",
          "lightingNote": "35字以内，光线观察与曝光建议",
          "suggestedFocal": "如 35mm 或 2× 或 4×（可为 null）",
          "suggestedEV": -0.3,
          "recommendedLook": {
            "title": "4到8字胶片风格标题",
            "rationale": "25字以内推荐理由",
            "recipeId": "必须从上面可用配方 ID 中选一个",
            "recipeStrength": 0.85,
            "warmth": 0.0,
            "grain": 0.08,
            "fade": 0.0,
            "paji13": {
              "exposure": 0,
              "brilliance": 0,
              "highlights": -10,
              "shadows": 8,
              "contrast": 5,
              "brightness": 0,
              "blackPoint": 0,
              "saturation": 0,
              "vibrance": 4,
              "warmth": 0,
              "tint": 0,
              "sharpness": 0,
              "clarity": 4
            }
          }
        }
        数值约束：recipeStrength 0~1，warmth -0.5~0.5，grain 0~0.35，fade 0~0.3；paji13 除 sharpness/clarity 为 0~30 外，其余在 -40~40 之间保持自然胶片感，切忌过度修图。
        """
        let rawText = try await generateJSON(prompt: prompt, jpegData: jpegData, apiKey: apiKey, model: model)
        return try GeminiResponseParser.parseCoach(jsonText: rawText, recipes: recipes, fallbackRecipeID: currentRecipe.id)
    }

    static func suggestColorLooks(
        jpegData: Data,
        recipes: [CameraRecipe],
        currentRecipe: CameraRecipe,
        userPrompt: String?,
        lockRecipeToCurrent: Bool,
        apiKey: String,
        model: GeminiModelOption
    ) async throws -> [GeminiLookSuggestion] {
        let trimmed = userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let recipeList = lockRecipeToCurrent
            ? "- \(currentRecipe.id): \(currentRecipe.name)（本卷照片锁定拍摄时的配方，仅微调强度与 13 项参数）"
            : recipes.map { "- \($0.id): \($0.name)" }.joined(separator: "\n")
        let intentLine = trimmed.isEmpty
            ? "用户未输入特定要求，请为这张照片设计 3 套气质迥异、审美高级的胶片调色方案。"
            : "用户自然语言调色意图：「\(trimmed)」。请紧扣用户意图设计 2 套精致克制的胶片方案（第一套最贴合，第二套提供略有层次差异的备选）。"

        let prompt = """
        你是 OK Moment 的胶片暗房调色师（Intent -> EditStack）。请审视这张照片，只通过非破坏胶片参数实现高级电影/胶片审美，绝不胡乱拉爆饱和度或对比度。

        \(intentLine)

        可用配方（recipeId 必须精确取自左侧 ID）：
        \(recipeList)

        严格只输出一个 JSON 对象，格式如下：
        {
          "looks": [
            {
              "title": "4到8字中文风格名",
              "rationale": "28字以内简短胶片调色思路",
              "recipeId": "\(currentRecipe.id)",
              "recipeStrength": 0.9,
              "warmth": 0.0,
              "grain": 0.08,
              "fade": 0.04,
              "paji13": {
                "exposure": 0,
                "brilliance": 0,
                "highlights": -12,
                "shadows": 10,
                "contrast": 6,
                "brightness": 0,
                "blackPoint": 0,
                "saturation": 0,
                "vibrance": 6,
                "warmth": 0,
                "tint": 0,
                "sharpness": 0,
                "clarity": 5
              }
            }
          ]
        }
        数值约束：recipeStrength 0~1，warmth -0.6~0.6，grain 0~0.4，fade 0~0.35；paji13 除 sharpness/clarity 为 0~35 外，其余在 -50~50 之间。
        """
        let rawText = try await generateJSON(prompt: prompt, jpegData: jpegData, apiKey: apiKey, model: model)
        return try GeminiResponseParser.parseLooks(jsonText: rawText, recipes: recipes, fallbackRecipeID: currentRecipe.id)
    }

    private static func generateJSON(
        prompt: String,
        jpegData: Data,
        apiKey: String,
        model: GeminiModelOption
    ) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw GeminiAdvisorError.missingAPIKey }
        guard let url = GeminiResponseParser.endpointURL(model: model) else {
            throw GeminiAdvisorError.invalidEndpoint
        }
        let payload: [String: Any] = [
            "contents": [[
                "role": "user",
                "parts": [
                    ["text": prompt],
                    ["inline_data": [
                        "mime_type": "image/jpeg",
                        "data": jpegData.base64EncodedString()
                    ]]
                ]
            ]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "temperature": 0.35
            ]
        ]
        var request = URLRequest(url: url, timeoutInterval: 28)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiAdvisorError.emptyResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = extractErrorMessage(from: data) ?? "状态码 \(http.statusCode)"
            throw GeminiAdvisorError.httpError(http.statusCode, detail)
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw GeminiAdvisorError.emptyResponse
        }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GeminiAdvisorError.emptyResponse
        }
        return text
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let err = root["error"] as? [String: Any],
              let message = err["message"] as? String else { return nil }
        return String(message.prefix(120))
    }
}
#endif
