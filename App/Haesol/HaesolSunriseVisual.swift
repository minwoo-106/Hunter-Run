import SpriteKit
import UIKit

/// 두 단계 모두 전투 코어의 경과 시간을 사용하므로 카드 선택·일시정지 중에도 음영과 불길이 튀지 않는다.
@MainActor final class HaesolSunriseVisual: SKNode {
  private let beamPhase: Bool
  private let radius: CGFloat
  private let lifetime: Double
  private let ray = SKSpriteNode()
  private let jet = SKSpriteNode()
  private let back = SKSpriteNode()
  private let front = SKSpriteNode()
  private let scorch = SKSpriteNode()
  private let pressure = SKSpriteNode()
  private let ignition = SKSpriteNode()
  private let sphere = SKSpriteNode()
  private let flash = SKSpriteNode()
  private let groundGlow = SKSpriteNode()
  private struct Fault {
    let seam, ash: SKSpriteNode
    let x, y, bearing: Double
  }
  private var faults: [Fault] = []

  private struct Plume {
    let sprite: SKSpriteNode
    let dx, depth, rise, onset, spin: Double
    let dust: Bool
  }
  private var plumes: [Plume] = []
  private static let flame = SKTexture(imageNamed: "HSFxFlame")
  private static let smoke = SKTexture(imageNamed: "HSFxSmoke")
  private static let spark = SKTexture(imageNamed: "HSFxSpark")
  // 기존 잔불의 갈라진 한 갈래와 검붉게 착색한 연기. 물체 그림은 포함하지 않는다.
  private static let aftershock = SKTexture(imageNamed: "HSSunriseAftershock")

  /// 하나의 휘도 텍스처를 바닥 반사·플라스마 핵·국소 섬광이 공유한다.
  private static let radiance: SKTexture = {
    let dimension: CGFloat = 128
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(
      size: CGSize(width: dimension, height: dimension), format: format
    ).image { renderer in
      let alpha: [CGFloat] = [1, 0.94, 0.68, 0.18, 0]
      let stops: [CGFloat] = [0, 0.18, 0.34, 0.67, 1]
      let components = alpha.flatMap { opacity -> [CGFloat] in [1, 1, 1, opacity] }
      guard
        let gradient = CGGradient(
          colorSpace: CGColorSpaceCreateDeviceRGB(), colorComponents: components,
          locations: stops, count: stops.count)
      else { return }
      let middle = CGPoint(x: dimension / 2, y: dimension / 2)
      renderer.cgContext.drawRadialGradient(
        gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: dimension / 2,
        options: [])
    }
    return SKTexture(image: image)
  }()

  private struct Ember {
    let sprite: SKSpriteNode
    let angle, travel, lift, delay: Double
  }
  private var embers: [Ember] = []

  static func preload(atlas: SKTexture) {
    SKTexture.preload([atlas, flame, smoke, spark, radiance, aftershock], withCompletionHandler: {})
  }

  init(event: HaesolHit, atlas: SKTexture, reduced: Bool) {
    radius = event.radius
    lifetime = event.lifetime
    beamPhase = event.kind == "sunBeam"
    super.init()
    position = CGPoint(x: event.to.x, y: -event.to.y)
    func tile(_ rect: CGRect) -> SKTexture {
      let texture = SKTexture(rect: rect, in: atlas)
      texture.filteringMode = .linear
      return texture
    }
    // 아틀라스 좌표 원점은 왼쪽 아래. 상단은 천광/화염 기둥, 하단은 화염 전선/잔불이다.
    if beamPhase {
      ray.texture = tile(CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5))
      ray.size = CGSize(width: 95, height: 500)
      ray.anchorPoint = CGPoint(x: 0.5, y: 0.06)
      ray.blendMode = .add
      addChild(ray)
      return
    }

    let groundDepth = 100 + event.to.y - 4000
    // 전장 바닥은 -100, 이 효과의 부모는 4000이다. 폭발 반경이 커져도 지면 효과가 바닥 아래로 내려가지 않게 한다.
    let groundLayer = -4080.0
    prepare(
      groundGlow, texture: Self.radiance, width: 2.7, height: 1.85,
      color: UIColor(red: 1, green: 0.34, blue: 0.07, alpha: 1), depth: groundLayer)
    prepare(
      pressure, texture: tile(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)), width: 2.13,
      height: 1.69,
      color: UIColor(red: 1, green: 0.86, blue: 0.57, alpha: 1), depth: groundLayer + 2)
    pressure.colorBlendFactor = 0.83
    if !reduced {
      ignition.size = CGSize(width:radius*0.86,height:radius*0.86*5/6)
      ignition.zPosition = groundLayer + 3
      ignition.blendMode = .add
      addChild(ignition)
    }
    scorch.texture = tile(CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
    scorch.size = CGSize(width: radius * 2.03, height: radius * 1.75)
    scorch.zPosition = groundLayer + 1
    addChild(scorch)
    if !reduced {
      let vein = SKTexture(rect: CGRect(x: 0, y: 0, width: 0.5, height: 1), in: Self.aftershock)
      let smoke = SKTexture(rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), in: Self.aftershock)
      for i in 0..<3 {
        let angle = Double(i) * 2 * .pi / 3 + 0.33
        let x = radius * 0.21 * cos(angle), y = radius * 0.14 * sin(angle)
        let seam = SKSpriteNode(texture: vein)
        seam.position = CGPoint(x: x, y: y)
        seam.size = CGSize(width: radius * 0.50, height: radius * 0.15)
        seam.zRotation = angle; seam.zPosition = groundLayer + 1.50
        addChild(seam)
        let ash = SKSpriteNode(texture: smoke)
        ash.size = CGSize(width: radius * 0.30, height: radius * 0.22)
        ash.zPosition = groundLayer + 1.65
        addChild(ash)
        faults.append(Fault(seam: seam, ash: ash, x: x, y: y, bearing: angle))
      }
    }

    // 화면 안쪽 불벽은 해솔 뒤로, 앞쪽 불벽은 해솔 앞으로 지나간다.
    // 반쪽 그림을 한 판처럼 정렬해 중앙의 투명 영역으로 전장을 계속 보여준다.
    back.texture = tile(CGRect(x: 0, y: 0.25, width: 0.5, height: 0.25))
    front.texture = tile(CGRect(x: 0, y: 0, width: 0.5, height: 0.25))
    back.anchorPoint = CGPoint(x: 0.5, y: 0)
    front.anchorPoint = CGPoint(x: 0.5, y: 1)
    back.zPosition = max(groundLayer + 3, groundDepth - radius * 0.36)
    front.zPosition = groundDepth + radius * 0.7
    for wall in [back, front] {
      wall.size = CGSize(width: radius * 2.18, height: radius * 1.22)
      addChild(wall)
    }
    jet.texture = tile(CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
    jet.size = CGSize(width: radius * 0.98, height: radius * 1.2)
    jet.anchorPoint = CGPoint(x: 0.5, y: 0.09)
    jet.zPosition = 1
    addChild(jet)
    prepare(
      sphere, texture: Self.radiance, width: 1.28, height: 1.1,
      color: UIColor(red: 1, green: 0.69, blue: 0.20, alpha: 1), depth: 1.05)
    prepare(
      flash, texture: Self.radiance, width: 2.55, height: 1.68,
      color: UIColor(red: 1, green: 0.94, blue: 0.78, alpha: 1), depth: 3)
    for i in 0..<(reduced ? 4 : 8) {
      let angle = (Double(i) + 0.28) * 2.39996
      addPlume(
        dx: cos(angle) * 0.55, depth: sin(angle) * 0.21, width: 0.71 + Double(i % 3) * 0.09,
        rise: 0.18 + Double(i % 4) * 0.055, onset: 0.025 + Double(i % 5) * 0.032,
        spin: sin(angle) * 0.49, dust: false, index: i)
    }
    for i in 0..<(reduced ? 4 : 10) {
      let angle = Double(i) * 2 * .pi / (reduced ? 4 : 10) + 0.25
      addPlume(
        dx: cos(angle) * 0.91, depth: sin(angle) * 0.56, width: 0.47 + Double(i % 3) * 0.07,
        rise: 0.07 + Double(i % 4) * 0.032, onset: 0.11 + Double(i % 4) * 0.05,
        spin: cos(angle) * 0.28, dust: true, index: i)
    }
    guard !reduced else { return }
    for i in 0..<16 {
      // 같은 발동을 재생하면 같은 파편이 보이도록 고정된 분산을 쓴다.
      let angle = Double(i) * 2.39996 + Double(event.id % 23) * 0.13
      let weight = Double((i * 17 + 3) % 13) / 12
      let tint =
        i.isMultiple(of: 3)
        ? UIColor(red: 1, green: 0.91, blue: 0.58, alpha: 1)
        : UIColor(red: 1, green: 0.49, blue: 0.13, alpha: 1)
      let spark = SKSpriteNode(
        texture: Self.spark, color: tint,
        size: CGSize(width: 5 + weight * 3, height: 8 + weight * 6))
      spark.colorBlendFactor = 1
      spark.blendMode = .add
      spark.zPosition = 2
      addChild(spark)
      embers.append(
        Ember(
          sprite: spark, angle: angle, travel: radius * (0.4 + weight * 0.68),
          lift: 29 + weight * 71, delay: Double(i % 4) * 0.031))
    }
  }

  required init?(coder aDecoder: NSCoder) { return nil }

  private func prepare(
    _ node: SKSpriteNode, texture: SKTexture, width: Double, height: Double, color: UIColor,
    depth: Double
  ) {
    node.texture = texture
    node.size = CGSize(width: radius * width, height: radius * height)
    node.color = color
    node.colorBlendFactor = 1
    node.blendMode = .add
    node.zPosition = depth
    addChild(node)
  }

  private func addPlume(
    dx: Double, depth: Double, width: Double, rise: Double, onset: Double,
    spin: Double, dust: Bool, index: Int
  ) {
    // 뒤쪽은 적갈색이고 맨 앞은 황백색이다. 바깥쪽 먼지는 일반 알파로 그려 안쪽의 윤곽을 살린다.
    let tint: UIColor
    if dust {
      tint = UIColor(red: 0.70, green: 0.34 + Double(index % 3) * 0.07, blue: 0.19, alpha: 1)
    } else if depth > 0.05 {
      tint = UIColor(red: 1, green: 0.35, blue: 0.08, alpha: 1)
    } else {
      tint = UIColor(red: 1, green: 0.63 + Double(index % 3) * 0.11, blue: 0.21, alpha: 1)
    }
    let node = SKSpriteNode(
      texture: dust ? Self.smoke : Self.flame, color: tint,
      size: CGSize(width: width * radius, height: width * radius * (dust ? 0.69 : 1.10)))
    node.colorBlendFactor = 1
    node.blendMode = dust || depth > 0.05 ? .alpha : .add
    node.zPosition = dust ? (depth > 0 ? -3 : 1.25) : (depth > 0 ? -2 : 1.15)
    addChild(node)
    plumes.append(
      Plume(sprite: node, dx: dx, depth: depth, rise: rise, onset: onset, spin: spin, dust: dust))
  }

  private func smooth(_ value: Double) -> Double {
    let t = max(0, min(1, value))
    return t * t * (3 - 2 * t)
  }

  func sample(progress p: Double, reduced: Bool) {
    if beamPhase {
      let drop = smooth((p - 0.10) / 0.71)
      ray.position.y = reduced ? 0 : 208 * (1 - drop)
      ray.xScale = reduced ? 0.78 : 0.46 + 0.54 * drop
      ray.alpha = (reduced ? 0.63 : 0.96) * smooth(p / 0.35)
      return
    }
    let seconds = p * lifetime
    ignition.isHidden = reduced || seconds >= 0.62
    if !ignition.isHidden {
      ignition.texture = HaesolCombatSprites.texture(sheet:HaesolSolarSheet.dawn.rawValue,frame:min(11,Int(seconds*12/0.62)))
      ignition.alpha = 0.83 * (1 - smooth((seconds-0.39)/0.23))
    }
    // 첫 충격은 바닥을 얕게 훑고, 뒤이어 높은 불벽이 차오른다.
    let frontT = min(1, seconds / 0.30)
    pressure.setScale(reduced ? 1 : 0.10 + 0.90 * (1 - pow(1 - frontT, 2)))
    pressure.alpha = reduced ? 0 : 0.74 * (1 - smooth((seconds - 0.12) / 0.34))
    groundGlow.setScale(reduced ? 1 : 0.35 + 0.65 * smooth(seconds / 0.30))
    groundGlow.alpha = (reduced ? 0.21 : 0.51) * (1 - smooth((seconds - 0.24) / 1.16))
    flash.setScale(reduced ? 1 : 0.39 + 0.61 * smooth(seconds / 0.14))
    flash.alpha = reduced ? 0 : 0.84 * (1 - smooth(seconds / 0.17))
    let expansion = min(1, max(0, (seconds - 0.065) / 0.46))
    let wave = reduced ? 1 : 0.08 + 0.92 * (1 - pow(1 - expansion, 2.4))
    let wallOpacity =
      (reduced ? 0.55 : 0.92) * smooth(seconds / 0.13) * (1 - smooth((seconds - 0.46) / 0.83))
    for wall in [back, front] {
      wall.xScale = wave
      wall.yScale = wave * (reduced ? 0.94 : 1 + 0.07 * sin(.pi * p))
      wall.alpha = wallOpacity
    }
    let breath = smooth(seconds / 0.31)
    jet.xScale = reduced ? 0.68 : (0.36 + 0.77 * breath) * (1 - 0.26 * smooth(seconds / 0.92))
    jet.yScale = reduced ? 0.74 : 0.29 + 0.78 * breath
    jet.alpha = (reduced ? 0.60 : 0.92) * (1 - smooth((seconds - 0.42) / 0.60))
    let lift = reduced ? 0.22 : (0.08 + 0.33 * smooth(seconds / 0.83))
    sphere.position.y = radius * lift
    sphere.setScale(reduced ? 0.78 : (0.33 + 0.70 * breath))
    sphere.alpha = (reduced ? 0.47 : 0.96) * (1 - smooth((seconds - 0.28) / 0.66))
    scorch.alpha =
      (reduced ? 0.48 : 0.88) * smooth(seconds / 0.36) * (1 - smooth((p - 0.68) / 0.32))
    scorch.setScale(reduced ? 1 : 0.70 + 0.30 * breath)
    for (i, fault) in faults.enumerated() {
      let age = seconds - 0.25 - Double(i) * 0.075
      let cooling = 1 - smooth((seconds - 0.85) / 0.60)
      fault.seam.xScale = 0.56 + 0.44 * smooth(age / 0.31)
      fault.seam.alpha = reduced ? 0 : 0.94 * smooth(age / 0.19) * cooling
      let drift = smooth((age - 0.09) / 0.77)
      fault.ash.position = CGPoint(x: fault.x + radius * 0.044 * cos(fault.bearing) * drift,
                                   y: fault.y + radius * (0.017 + 0.079 * drift))
      fault.ash.setScale(0.58 + 0.50 * drift)
      fault.ash.alpha = reduced ? 0 : 0.88 * smooth((age - 0.09) / 0.27) * cooling
    }
    for plume in plumes {
      let age = seconds - plume.onset
      let duration = plume.dust ? 1.72 : 0.84
      let t = min(1, max(0, age / duration))
      let outward = reduced ? 0.76 : 0.08 + 0.92 * (1 - pow(1 - t, plume.dust ? 3.8 : 2.1))
      plume.sprite.position = CGPoint(
        x: radius * plume.dx * outward,
        y: radius * (plume.depth * outward + plume.rise * (reduced ? 0.65 : smooth(t / 0.81))))
      let spread = plume.dust ? 0.36 + 0.83 * smooth(t / 0.76) : 0.36 + 0.92 * smooth(t / 0.42)
      plume.sprite.setScale(reduced ? 0.72 : spread)
      plume.sprite.zRotation = plume.spin * (reduced ? 0.7 : 0.24 + 1.3 * t)
      plume.sprite.alpha =
        (plume.dust ? 0.42 : 0.95) * (reduced ? 0.7 : 1) * smooth(t / 0.20)
        * (1 - smooth((t - 0.36) / 0.64))
    }
    for ember in embers {
      let t = max(0, min(1, (p - ember.delay) / (1 - ember.delay)))
      let outward = 1 - pow(1 - t, 2)
      ember.sprite.position = CGPoint(
        x: cos(ember.angle) * ember.travel * outward,
        y: sin(ember.angle) * ember.travel * 0.70 * outward + 4 * ember.lift * t * (1 - t))
      ember.sprite.zRotation = ember.angle + t * 2.4
      ember.sprite.alpha = reduced ? 0 : smooth(t / 0.06) * (1 - smooth((t - 0.30) / 0.67))
      ember.sprite.setScale(1 - 0.65 * t)
    }
  }
}
