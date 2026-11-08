import UIKit

/// Fixed, local illustration used to compare recipe colors. No network image dependency.
enum SampleScene {
    static func data() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800), format: format).image { renderer in
            let ctx = renderer.cgContext
            UIColor(red: 0.83, green: 0.83, blue: 0.74, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
            UIColor(red: 0.59, green: 0.69, blue: 0.68, alpha: 1).setFill()
            ctx.fill(CGRect(x: 45, y: 40, width: 320, height: 440))
            UIColor(red: 0.91, green: 0.88, blue: 0.76, alpha: 1).setFill()
            ctx.fill(CGRect(x: 195, y: 40, width: 12, height: 440))
            ctx.fill(CGRect(x: 45, y: 240, width: 320, height: 12))
            UIColor(red: 0.59, green: 0.40, blue: 0.27, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 530, width: 600, height: 270))
            UIColor.black.withAlphaComponent(0.14).setFill()
            ctx.fillEllipse(in: CGRect(x: 100, y: 650, width: 400, height: 55))
            UIColor(red: 0.91, green: 0.86, blue: 0.72, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 140, y: 475, width: 170, height: 190), cornerRadius: 25).fill()
            UIColor(red: 0.26, green: 0.22, blue: 0.16, alpha: 1).setFill()
            ctx.fillEllipse(in: CGRect(x: 150, y: 485, width: 150, height: 32))
            UIColor(red: 0.92, green: 0.49, blue: 0.15, alpha: 1).setFill()
            ctx.fillEllipse(in: CGRect(x: 350, y: 590, width: 110, height: 100))
            UIColor(red: 0.21, green: 0.34, blue: 0.24, alpha: 1).setStroke()
            ctx.setLineWidth(9)
            ctx.move(to: CGPoint(x: 465, y: 540)); ctx.addLine(to: CGPoint(x: 445, y: 240)); ctx.strokePath()
            UIColor(red: 0.24, green: 0.40, blue: 0.28, alpha: 1).setFill()
            for (x, y) in [(380, 270), (445, 340), (385, 410)] {
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: 90, height: 40))
            }
            UIColor(red: 0.68, green: 0.47, blue: 0.37, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 410, y: 485, width: 110, height: 120), cornerRadius: 20).fill()
        }
        return image.jpegData(compressionQuality: 0.95)!
    }
}
