import SpriteKit
import UIKit

@MainActor final class HaesolEnemyWarning: SKSpriteNode {
  init(dust: SKTexture) {
    super.init(texture: dust, color: .clear, size: .zero)
    zPosition = 8
  }

  required init?(coder: NSCoder) { return nil }

  func place(_ warning: HaesolRushWarning) {
    position = CGPoint(x: warning.center.x, y: -warning.center.y)
    size = CGSize(width: warning.length, height: warning.width)
    zRotation = -warning.angle
    alpha = warning.opacity
  }
}
