import SpriteKit
import UIKit

@MainActor final class HaesolEnemyWarning: SKNode {
  private let targetMark = SKSpriteNode(texture: HaesolEnemyWarning.targetTexture)
  private var arrows: [SKSpriteNode] = []

  private static func texture(_ draw: (CGContext) -> Void) -> SKTexture {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    let image = UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28), format: format).image {
      let context = $0.cgContext
      context.translateBy(x: 14, y: 14)
      context.setLineCap(.round)
      context.setLineJoin(.round)
      draw(context)
    }
    return SKTexture(image: image)
  }

  private static func ink(_ path: CGPath, in context: CGContext) {
    for (width, color) in [(CGFloat(5.4), UIColor(red: 0.19, green: 0.08, blue: 0.06, alpha: 1)),
                           (2.3, UIColor(red: 1, green: 0.77, blue: 0.35, alpha: 1))] {
      context.addPath(path)
      context.setStrokeColor(color.cgColor)
      context.setLineWidth(width)
      context.strokePath()
    }
  }

  private static let arrowTexture = texture { context in
    let path = CGMutablePath()
    path.move(to: CGPoint(x: -4, y: -5))
    path.addLine(to: CGPoint(x: 3, y: 0))
    path.addLine(to: CGPoint(x: -4, y: 5))
    ink(path, in: context)
  }
  private static let targetTexture = texture { context in
    for _ in 0..<4 {
      let path = CGMutablePath()
      path.move(to: CGPoint(x: 4.5, y: -10))
      path.addLine(to: CGPoint(x: 10, y: -10))
      path.addLine(to: CGPoint(x: 10, y: -4.5))
      ink(path, in: context)
      context.rotate(by: .pi / 2)
    }
  }

  override init() {
    super.init()
    addChild(targetMark)
  }
  required init?(coder: NSCoder) { return nil }

  func place(_ path: HaesolWarningPath, narrow: Bool, reduced: Bool, time: Double) {
    targetMark.position = CGPoint(x: path.target.x, y: -path.target.y)
    targetMark.size = CGSize(width: narrow ? 22 : 28, height: narrow ? 22 : 28)
    while arrows.count < path.markerCount {
      let arrow = SKSpriteNode(texture: Self.arrowTexture)
      addChild(arrow)
      arrows.append(arrow)
    }
    for (i, arrow) in arrows.enumerated() {
      arrow.isHidden = i >= path.markerCount
      guard !arrow.isHidden else { continue }
      let point = path.marker(at: i)
      arrow.position = CGPoint(x: point.x, y: -point.y)
      arrow.zRotation = -path.angle
      arrow.size = CGSize(width: narrow ? 19 : 25, height: narrow ? 19 : 25)
      arrow.alpha = reduced ? 0.92 : 0.85 + 0.15 * sin(time * 6 - Double(i) * 0.55)
    }
  }
}
