import SpriteKit
import SwiftUI
import UIKit

/// 화면 좌표와 출격 상태는 전투 코어에서 분리한다. 이 뷰는 터치 이벤트를 소유하지 않는다.
struct HaesolArena: UIViewRepresentable {
  @ObservedObject var runtime: HaesolRuntime
  let reduceMotion: Bool
  @Environment(\.scenePhase) private var phase
  init(runtime: HaesolRuntime, reduceMotion: Bool) {
    self.runtime = runtime
    self.reduceMotion = reduceMotion
  }

  func makeCoordinator() -> Driver { Driver(runtime) }
  func makeUIView(context: Context) -> SKView {
    let view = SKView()
    view.isUserInteractionEnabled = false
    view.isAccessibilityElement = false
    view.ignoresSiblingOrder = true
    view.shouldCullNonVisibleNodes = true
    view.preferredFramesPerSecond = 30
    context.coordinator.attach(view)
    return view
  }
  func updateUIView(_ view: SKView, context: Context) {
    context.coordinator.sync(foreground: phase == .active, reduced: reduceMotion)
  }
  static func dismantleUIView(_ view: SKView, coordinator: Driver) {
    coordinator.stop()
    view.presentScene(nil)
  }

  @MainActor final class Driver: NSObject {
    private weak var runtime: HaesolRuntime?
    private weak var view: SKView?
    private let field = HaesolFieldRenderer()
    private var display: CADisplayLink?
    private var lastTick: CFTimeInterval?
    private var reduced = false
    init(_ runtime: HaesolRuntime) { self.runtime = runtime }
    func attach(_ view: SKView) {
      self.view = view
      view.presentScene(field.scene)
      let clock = CADisplayLink(target: self, selector: #selector(frame(_:)))
      clock.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
      clock.isPaused = true
      clock.add(to: .main, forMode: .common)
      display = clock
    }
    func sync(foreground: Bool, reduced: Bool) {
      self.reduced = reduced
      guard let runtime, let run = runtime.battle else {
        suspend()
        return
      }
      let playing = foreground && runtime.screen == .battle && !run.paused && run.cards.isEmpty
      // 진행 중에는 디스플레이 링크가 그림을 갱신한다. HUD 알림마다 같은 전투를 한 번 더 그리지 않는다.
      if foreground, let view, !playing || display?.isPaused != false {
        field.paint(run, in: view.bounds.size, reduced: reduced, aim: runtime.aiming)
      }
      if playing {
        view?.isPaused = false
        display?.isPaused = false
      } else {
        suspend()
      }
    }
    private func suspend() {
      display?.isPaused = true
      view?.isPaused = true
      lastTick = nil
    }
    func stop() {
      suspend()
      display?.invalidate()
      display = nil
    }
    @objc private func frame(_ clock: CADisplayLink) {
      guard let runtime, let view, view.window != nil else {
        lastTick = nil
        return
      }
      let dt = lastTick.map { min(0.1, max(0, clock.timestamp - $0)) } ?? 0
      lastTick = clock.timestamp
      runtime.tick(dt)
      guard let run = runtime.battle else {
        suspend()
        return
      }
      field.paint(run, in: view.bounds.size, reduced: reduced, aim: runtime.aiming)
      if run.paused || !run.cards.isEmpty { suspend() }
    }
  }
}

extension HaesolPoint {
  fileprivate var arenaPoint: CGPoint { CGPoint(x: x, y: -y) }
}

@MainActor private final class HaesolFieldRenderer {
  let scene = SKScene(size: CGSize(width: 844, height: 390))
  private let camera = SKCameraNode(), world = SKNode()
  private let shade = SKSpriteNode(color: .black, size: .zero)
  private let reticle = SKNode()
  private var textures: [String: SKTexture] = [:]
  private var motionFrames: [String: [SKTexture]] = [:]
  private var actor: FieldActor?
  private var allies: [FieldActor] = []
  private var enemies: [Int: FieldActor] = [:]
  private var props: [Int: SKSpriteNode] = [:]
  private var warnings: [Int: HaesolEnemyWarning] = [:]
  private var lodgedKnives: [Int: SKNode] = [:]
  private var drops: [Int: SKSpriteNode] = [:]
  private var supplyNode: SKNode?
  private var effects: [Int: SKNode] = [:]
  private var stageID = 0
  private var lastPlayer: CGPoint?
  private var lastActorTime: Double = -1
  private let gold = UIColor(red: 1, green: 0.70, blue: 0.24, alpha: 1)
  private let ice = UIColor(red: 0.40, green: 0.93, blue: 1, alpha: 1)
  private let ember = UIColor(red: 1, green: 0.32, blue: 0.13, alpha: 1)
  private let violet = UIColor(red: 0.78, green: 0.54, blue: 1, alpha: 1)
  private let leaf = UIColor(red: 0.48, green: 1, blue: 0.64, alpha: 1)

  init() {
    scene.scaleMode = .resizeFill
    scene.backgroundColor = UIColor(white: 0.065, alpha: 1)
    scene.addChild(world)
    scene.addChild(camera)
    scene.camera = camera
    camera.addChild(shade)
    shade.zPosition = 3500
    shade.alpha = 0
    for i in 0..<4 {
      let mark = ring(26, gold, 2, arc: .pi / 4)
      mark.zRotation = CGFloat(i) * .pi / 2
      reticle.addChild(mark)
    }
    reticle.addChild(ring(4, .white, 1))
    reticle.zPosition = 4050
    reticle.isHidden = true
    scene.addChild(reticle)
  }
  private func texture(_ name: String) -> SKTexture {
    if let cached = textures[name] { return cached }
    let image = SKTexture(imageNamed: name)
    image.filteringMode = .linear
    textures[name] = image
    return image
  }
  private func setup(_ run: HaesolBattle) {
    world.removeAllChildren()
    enemies.removeAll()
    props.removeAll()
    drops.removeAll()
    supplyNode = nil
    effects.removeAll()
    warnings.removeAll()
    lodgedKnives.removeAll()
    allies.removeAll()
    textures.removeAll()
    motionFrames.removeAll()
    lastPlayer = nil
    lastActorTime = -1
    stageID = run.stageID
    let stage = HaesolCampaign.stages[stageID - 1]
    if stageID >= 24 || run.sunReady {
      HaesolSunriseVisual.preload(atlas: HaesolCombatSprites.flareAtlas)
    }
    HaesolCombatSprites.preload(flame: run.hasFlame, support: run.stageID >= 3)
    let ground = texture("HSField\(stage.chapter)")
    let cell = CGSize(width: 254, height: 254)
    let group = SKTileGroup(tileDefinition: SKTileDefinition(texture: ground, size: cell))
    let tiles = SKTileMapNode(
      tileSet: SKTileSet(tileGroups: [group]), columns: Int(ceil(run.worldWidth / 254)),
      rows: Int(ceil(run.worldHeight / 254)), tileSize: cell, fillWith: group)
    tiles.anchorPoint = CGPoint(x: 0, y: 1)
    tiles.zPosition = -100
    world.addChild(tiles)
    let age = stage.age
    actor = addActor("HSHunter\(age)", height: 68, accent: gold)
    for (i, threshold) in [3, 8, 14, 19].enumerated() where stageID >= threshold {
      let role = ["Warrior", "Archer", "Mage", "Cleric"][i]
      allies.append(addActor("HSAlly" + role, height: 64, accent: ice, stepOffset: Double(i + 1) / 5))
    }
    for item in run.terrain {
      let shutter = item.kind == "shutter"
      let prop: String
      if shutter {
        prop = "Shutter"
      } else if stage.chapter >= 5 {
        prop = "Pillar"
      } else {
        prop = ["Pillar", "Road", "Crates"][(item.id + stage.chapter) % 3]
      }
      let node = SKSpriteNode(texture: texture("HSProp" + prop))
      node.position = item.center.arenaPoint
      if shutter {
        node.size = CGSize(
          width: max(item.width, item.height), height: min(item.width, item.height) + 4)
        if item.width < item.height { node.zRotation = .pi / 2 }
      } else {
        node.size = CGSize(width: item.width, height: item.height)
      }
      node.zPosition = 100 + item.center.y
      world.addChild(node)
      props[item.id] = node
    }
  }
  private func addActor(_ name: String, height: CGFloat, accent: UIColor? = nil, stepOffset: Double = 0) -> FieldActor {
    let hero = name.hasPrefix("HSHunter")
    let sheetName = hero ? "HSMotion" + String(name.dropFirst("HSHunter".count)) : "HSMotion" + String(name.dropFirst(2))
    let frames: [SKTexture]
    if let cached = motionFrames[sheetName] { frames = cached }
    else {
      let sheet = texture(sheetName)
      let rows = hero ? 3 : 1
      frames = (0..<(rows * 4)).map { index in
        let row = index / 4
        let region = CGRect(x: CGFloat(index % 4) / 4, y: CGFloat(rows - 1 - row) / CGFloat(rows),
                            width: 0.25, height: 1 / CGFloat(rows))
        let frame = SKTexture(rect: region, in: sheet)
        frame.filteringMode = .linear
        return frame
      }
      motionFrames[sheetName] = frames
    }
    let item = FieldActor(texture: texture(name), frames: frames, height: height, accent: accent, hero: hero, stepOffset: stepOffset)
    world.addChild(item.node)
    return item
  }
  func paint(_ run: HaesolBattle, in viewport: CGSize, reduced: Bool, aim: HaesolPoint?) {
    guard viewport.width > 1, viewport.height > 1 else { return }
    if run.stageID != stageID { setup(run) }
    if scene.size != viewport { scene.size = viewport }
    let sun = run.effects.last { $0.kind == "sun" }
    let windup = run.effects.last { $0.kind == "sunBeam" }
    // 평소 배율에서 착탄점 쪽으로만 중심을 옮겨 불길이 화면 가장자리를 넘도록 한다.
    let framing = HaesolSunriseVisual.framing(windup: windup, impact: sun, reduced: reduced)
    let scale = 430 / viewport.height
    camera.setScale(scale)
    let halfX = min(run.worldWidth / 2, viewport.width * scale / 2)
    let halfY = min(run.worldHeight / 2, viewport.height * scale / 2)
    let target = (sun ?? windup)?.to ?? run.player
    let focusX = run.player.x + (target.x - run.player.x) * 0.56 * framing
    let focusY = run.player.y + (target.y - run.player.y) * 0.56 * framing
    let shake = reduced ? 0 : (sun.map { 3.5 * pow(max(0, 1 - ($0.lifetime - $0.remaining) / 0.22), 2) } ?? 0)
    camera.position = CGPoint(
      x: max(halfX, min(run.worldWidth - halfX, focusX)) + shake * sin(run.elapsed * 60),
      y: -max(halfY, min(run.worldHeight - halfY, focusY)) + shake * cos(run.elapsed * 58))
    shade.size = viewport
    let chargingShade = windup.map { (reduced ? 0.13 : 0.52) * sin((1 - $0.remaining / $0.lifetime) * 1.5) }
    let dispersingShade = sun.map { (reduced ? 0.08 : 0.27) * pow($0.remaining / $0.lifetime, 4) }
    shade.alpha = chargingShade ?? dispersingShade ?? 0
    let bounds = CGRect(
      x: camera.position.x - halfX - 100, y: camera.position.y - halfY - 100,
      width: halfX * 2 + 200, height: halfY * 2 + 200)
    let player = run.player.arenaPoint
    if let aim, run.sunReady {
      let dx = aim.x - run.player.x
      let dy = aim.y - run.player.y
      let clamp = min(1, 425 / max(1, hypot(dx, dy)))
      reticle.position = CGPoint(
        x: min(run.worldWidth, max(0, run.player.x + dx * clamp)),
        y: -min(run.worldHeight, max(0, run.player.y + dy * clamp)))
      reticle.isHidden = false
    } else {
      reticle.isHidden = true
    }
    let moved = lastPlayer.map { hypot($0.x - player.x, $0.y - player.y) > 0.05 } ?? false
    if run.elapsed != lastActorTime {
      actor?.place(
        player, facing: player.x - (lastPlayer?.x ?? player.x), time: run.elapsed,
        stepping: moved && !reduced, reduced: reduced)
      for (i, ally) in allies.enumerated() {
        ally.node.isHidden = run.stageID == 36 && i < run.escortCount
        guard !ally.node.isHidden, let role = HaesolCompanion(rawValue: i) else { continue }
        let action = run.effects.last { $0.kind == role.skill }
        var feet = role.feet(in: run).arenaPoint
        if let action {
          let launch = action.from.arenaPoint
          let follow = max(0, min(1,(1 - action.remaining/action.lifetime - 0.42)/0.58))
          feet = CGPoint(x: launch.x + (feet.x-launch.x)*follow, y: launch.y + (feet.y-launch.y)*follow)
        }
        ally.place(
          feet,
          facing: (lastPlayer?.x ?? player.x) - player.x,
          time: run.elapsed + Double(i) * 0.2, stepping: moved && !reduced, reduced: reduced)
        ally.supportPose(role, action: action, reduced: reduced)
      }
      lastPlayer = player
      lastActorTime = run.elapsed
    }
    actor?.recoil(run.effects.last { $0.kind == "hurt" }, reduced: reduced)
    var enemyHits = [Int: HaesolHit]()
    for effect in run.effects where effect.kind == "hit" {
      if let target = effect.targetID { enemyHits[target] = effect }
    }
    for piece in run.terrain where piece.kind == "shutter" {
      guard let node = props[piece.id] else { continue }
      node.alpha = piece.closed ? 1 : (piece.warning ? 0.78 : 0.24)
      node.color = piece.warning ? ember : .white
      node.colorBlendFactor = piece.warning ? 0.7 : 0
    }
    var visibleEnemies = Set<Int>()
    var piercedEnemies = Set<Int>()
    var telegraphs = Set<Int>()
    let mapViewport = CGRect(x: bounds.minX, y: -bounds.maxY, width: bounds.width, height: bounds.height)
    for enemy in run.enemies {
      if let aim = enemy.warningTarget {
        let path = HaesolWarningPath(source: enemy.position, target: aim)
        if path.intersects(mapViewport) {
          telegraphs.insert(enemy.id)
          let warning = warnings[enemy.id] ?? HaesolEnemyWarning()
          if warning.parent == nil {
            // 가장 밝은 해오름 섬광(4003) 위, 플레이어 조준점(4050) 아래에 표시한다.
            warning.zPosition = 4030
            world.addChild(warning)
            warnings[enemy.id] = warning
          }
          warning.place(path, narrow: enemy.kind == "mage", reduced: reduced, time: run.elapsed)
        }
      }
      guard bounds.contains(enemy.position.arenaPoint) else { continue }
      visibleEnemies.insert(enemy.id)
      let previousX = enemies[enemy.id]?.node.position.x
      let item: FieldActor
      if let existing = enemies[enemy.id] {
        item = existing
      } else {
        let suffix =
          [
            "wolf": "Wolf", "scout": "Scout", "guard": "Guard", "mage": "Mage", "elite": "Elite",
            "boss": "Boss",
          ][enemy.kind] ?? "Wolf"
        item = addActor("HSEnemy" + suffix, height: enemy.radius * 2.75 + 9,
                        stepOffset: Double(enemy.id % 13) / 13)
        enemies[enemy.id] = item
      }
      // 왼쪽을 보는 원화다. 측면 부대와 유인된 적도 실제 움직임을 향해 걸어야 한다.
      let facing = enemy.warningTarget.map { enemy.position.x - $0.x }
        ?? previousX.map { Double($0) - enemy.position.x } ?? (enemy.position.x - run.player.x)
      item.place(
        enemy.position.arenaPoint, facing: facing,
        time: run.elapsed + Double(enemy.id % 11),
        stepping: !reduced && enemy.warningTarget == nil)
      if enemy.embedded > 0 {
        piercedEnemies.insert(enemy.id)
        let rack = lodgedKnives[enemy.id] ?? SKNode()
        if rack.parent == nil {
          item.node.addChild(rack)
          lodgedKnives[enemy.id] = rack
          rack.position.y = enemy.radius * 1.15
          rack.zPosition = 4
        }
        let visible = min(3,enemy.embedded)
        if rack.children.count != visible {
          rack.removeAllChildren()
          for index in 0..<visible {
            let hilt = Self.dagger(rank: 1, tint: violet, embedded: true)
            let side: CGFloat = index.isMultiple(of: 2) ? 1 : -1
            hilt.position = CGPoint(x: side * enemy.radius * 0.34, y: CGFloat(index)*2.4)
            hilt.zRotation = side > 0 ? .pi * 1.13 : -.pi * 0.16
            rack.addChild(hilt)
          }
        }
      }
      item.recoil(enemyHits[enemy.id], reduced: reduced)
      item.health(enemy.maxHP > 0 ? enemy.hp / enemy.maxHP : 0)
    }
    for id in enemies.keys.filter({ !visibleEnemies.contains($0) }) {
      enemies.removeValue(forKey: id)?.node.removeFromParent()
    }
    Self.removeMissing(&warnings, keeping: telegraphs)
    Self.removeMissing(&lodgedKnives, keeping: piercedEnemies)
    var visibleDrops = Set<Int>()
    for drop in run.drops where bounds.contains(drop.position.arenaPoint) {
      visibleDrops.insert(drop.id)
      let node = drops[drop.id] ?? SKSpriteNode()
      let coin = drop.currencyValue > 0
      node.texture = texture(coin ? "HSLootCoin" : "HSLootCrystal")
      let size: CGFloat = coin ? 19 : (drop.value > 2 ? 15 : 11)
      node.size = CGSize(width: size, height: size)
      if node.parent == nil {
        world.addChild(node)
        drops[drop.id] = node
        node.zPosition = 14
      }
      node.position = drop.position.arenaPoint
      if coin && !reduced { node.position.y += 1.6 * sin(run.elapsed * 4 + Double(drop.id % 7)) }
    }
    Self.removeMissing(&drops, keeping: visibleDrops)
    if let item = run.fieldSupply, bounds.contains(item.position.arenaPoint) {
      if supplyNode?.name != item.kind.rawValue {
        supplyNode?.removeFromParent()
        let marker = makeSupplyMarker(item.kind)
        world.addChild(marker)
        supplyNode = marker
      }
      supplyNode?.position = item.position.arenaPoint
      if !reduced { supplyNode?.position.y += 1.8 * sin(run.elapsed * 3.1) }
    } else {
      supplyNode?.removeFromParent()
      supplyNode = nil
    }
    var liveEffects = Set<Int>()
    var visibleSparks = 0
    for event in run.effects.reversed() {
      let a = event.from.arenaPoint
      let effectTarget = event.kind == "allyHeal" ? run.player : event.to
      let b = effectTarget.arenaPoint
      let span = CGRect(
        x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x) + 1, height: abs(a.y - b.y) + 1)
      let margin: Double
      switch event.kind {
      case "ripple" where event.flame == true: margin = event.radius*2.1
      case "lionCharge": margin = max(106,event.radius*3.4)
      case "lionFlank": margin = 280
      case "sunLance","lanceFall": margin = event.radius*1.43
      case "allyArrow","allyMage","allyShield","allyHeal": margin = max(75,event.radius)
      default: margin = event.radius
      }
      guard bounds.intersects(span.insetBy(dx: -margin, dy: -margin)) else { continue }
      // 넓은 범위 공격의 궤적과 적의 예고를 읽을 수 있도록 작은 피격 불꽃만 제한한다.
      if event.kind == "hit" || event.kind == "kill" {
        guard visibleSparks < (reduced ? 10 : 28) else { continue }
        visibleSparks += 1
      }
      liveEffects.insert(event.id)
      let node: SKNode
      if let previous = effects[event.id] {
        node = previous
      } else {
        let technique = HaesolSkillEffect(event: event.kind, skills: run.skills, awakenings: run.awakenings)
        node = build(event, reduced: reduced, technique: technique)
        world.addChild(node)
        // 해오름은 지형과 불벽의 깊이를 이 기준(4000)에서 계산한다.
        switch event.kind {
        case "quakeBed", "lionClash", "spiralBurn", "snare": node.zPosition = 10
        case "ripple" where event.flame == true: node.zPosition = 24
        case "allyArrow","allyMage","allyShield","allyHeal": node.zPosition = 26
        default: node.zPosition = node is HaesolSunriseVisual ? 4000 : 3900
        }
        effects[event.id] = node
      }
      let progress = 1 - max(0, min(1, event.remaining / event.lifetime))
      if let combat = node as? HaesolCombatSpriteNode {
        if event.kind == "lionFlank" {
          let footY = event.from.y+(event.to.y-event.from.y)*progress
          node.zPosition = CGFloat(100+footY-8)
        }
        if event.kind == "solarReturn" || event.kind == "lure" || event.kind == "ripple" || event.kind == "allyHeal" || event.knotAnchorID != nil {
          combat.updatePath(from:event.from,to:effectTarget)
        }
        combat.sample(progress: progress, reduced: reduced)
        continue
      }
      if event.kind == "knife" {
        if let pose = HaesolKnifeFlight.sample(event, reduced: reduced) {
          node.isHidden = false
          node.position = pose.point.arenaPoint
          node.zRotation = -pose.heading
          node.alpha = 1
        } else {
          node.isHidden = true
        }
        continue
      }
      if let sunrise = node as? HaesolSunriseVisual {
        sunrise.sample(progress: progress, reduced: reduced)
        continue
      }
      node.alpha = min(1, (1 - progress) * 2.2)
      if ["resonance", "level", "awakening"]
        .contains(event.kind)
      {
        node.setScale(reduced ? 1 : 0.55 + 0.45 * progress)
      }
    }
    Self.removeMissing(&effects, keeping: liveEffects)
  }
  private static func removeMissing<T: SKNode>(_ nodes: inout [Int: T], keeping ids: Set<Int>) {
    for id in nodes.keys.filter({ !ids.contains($0) }) {
      nodes.removeValue(forKey: id)?.removeFromParent()
    }
  }
  private func supplyLabel(_ text: String, size: CGFloat) -> SKLabelNode {
    let label = SKLabelNode(fontNamed: "AppleSDGothicNeo-Bold")
    label.attributedText = NSAttributedString(string: text, attributes: [
      .font: UIFont.boldSystemFont(ofSize: size), .foregroundColor: UIColor.white,
      .strokeColor: UIColor.black, .strokeWidth: -4
    ])
    label.verticalAlignmentMode = .center
    return label
  }
  private func makeSupplyMarker(_ kind: HaesolFieldSupply.Kind) -> SKNode {
    let magnet = kind == .magnet
    let tint = magnet ? ice : gold
    let badge = SKShapeNode(circleOfRadius: 17)
    badge.name = kind.rawValue
    badge.zPosition = 3000
    badge.fillColor = UIColor(white: 0.08, alpha: 0.90)
    badge.strokeColor = tint
    badge.lineWidth = 2
    if magnet {
      let path = CGMutablePath()
      path.move(to: CGPoint(x: -7, y: 8))
      path.addLine(to: CGPoint(x: -7, y: -1))
      path.addQuadCurve(to: CGPoint(x: 0, y: -9), control: CGPoint(x: -7, y: -9))
      path.addQuadCurve(to: CGPoint(x: 7, y: -1), control: CGPoint(x: 7, y: -9))
      path.addLine(to: CGPoint(x: 7, y: 8))
      let horseshoe = SKShapeNode(path: path)
      horseshoe.lineWidth = 5
      horseshoe.strokeColor = tint
      badge.addChild(horseshoe)
      for x in [-7.0, 7.0] {
        let tip = SKSpriteNode(color: .white, size: CGSize(width: 5, height: 4))
        tip.position = CGPoint(x: x, y: 6)
        badge.addChild(tip)
      }
    } else {
      let chest = SKShapeNode(rectOf: CGSize(width: 21, height: 15), cornerRadius: 3)
      chest.fillColor = UIColor.brown
      chest.strokeColor = tint
      chest.lineWidth = 2
      badge.addChild(chest)
      let band = SKSpriteNode(color: tint, size: CGSize(width: 21, height: 2))
      band.position.y = 1
      badge.addChild(band)
      badge.addChild(SKSpriteNode(color: .white, size: CGSize(width: 4, height: 5)))
    }
    let label = supplyLabel(magnet ? "자석" : "보물상자", size: 11)
    label.position.y = -25
    badge.addChild(label)
    return badge
  }

  private static func polygon(_ vertices: [CGPoint], color: UIColor) -> SKShapeNode {
    let path = CGMutablePath()
    if let first = vertices.first {
      path.move(to: first)
      for point in vertices.dropFirst() { path.addLine(to: point) }
      path.closeSubpath()
    }
    let shape = SKShapeNode(path: path)
    shape.fillColor = color
    shape.strokeColor = .clear
    return shape
  }
  private func ring(_ radius: CGFloat, _ color: UIColor, _ width: CGFloat, arc: CGFloat = .pi * 2)
    -> SKShapeNode
  {
    let path = CGMutablePath()
    path.addArc(
      center: .zero, radius: max(1, radius), startAngle: 0, endAngle: arc, clockwise: false)
    let node = SKShapeNode(path: path)
    node.strokeColor = color
    node.lineWidth = width
    node.fillColor = .clear
    return node
  }
  private func lance(_ length: CGFloat, width: CGFloat, color: UIColor) -> SKShapeNode {
    Self.polygon(
      [
        .zero, CGPoint(x: length * 0.32, y: width * 0.48), CGPoint(x: length, y: 0),
        CGPoint(x: length * 0.18, y: -width * 0.52),
      ], color: color)
  }
  private func burst(on node: SKNode, count: Int, radius: Double, color: UIColor, seed: Int) {
    for i in 0..<count {
      let angle = Double.pi * 2 * (Double(i) + Double(seed % 13) * 0.019) / Double(count)
      let size = radius * (0.21 + Double((i + seed) % 5) * 0.055)
      let ray = lance(size, width: max(1.2, size * 0.14), color: i % 3 == 0 ? .white : color)
      ray.position = CGPoint(x: cos(angle) * (radius - size), y: sin(angle) * (radius - size))
      ray.zRotation = angle
      node.addChild(ray)
    }
  }
  /// 칼끝이 원점이다. 명중했을 때 손잡이는 표적 밖에 걸치고 날은 몸 안에 묻힌다.
  private static func dagger(rank: Int, tint: UIColor, embedded: Bool = false) -> SKNode {
    let root = SKNode()
    let nose: CGFloat = embedded ? -6 : 0
    let shoulder: CGFloat = embedded ? -10 : -12 - CGFloat(rank)
    let w: CGFloat = embedded ? 1.7 : 2.1 + CGFloat(rank) * 0.28
    let facets = [CGPoint(x:nose,y:0),CGPoint(x:shoulder+2,y:w),
                  CGPoint(x:shoulder-2,y:0),CGPoint(x:shoulder+2,y:-w)]
    root.addChild(polygon(facets, color: UIColor(red:0.24,green:0.31,blue:0.42,alpha:1)))
    root.addChild(polygon([facets[0],facets[1],facets[2]],color:.white))
    let hilt = SKSpriteNode(color:UIColor(red:0.22,green:0.14,blue:0.13,alpha:1),
                            size:CGSize(width:6,height:2.8))
    hilt.position.x = shoulder-3.4
    root.addChild(hilt)
    let stop = SKSpriteNode(color:tint,size:CGSize(width:1.7,height:w*2.6))
    stop.position.x = shoulder
    root.addChild(stop)
    if rank >= 2 {
      let edge = polygon([facets[0],CGPoint(x:shoulder+2,y:-w),CGPoint(x:shoulder+3,y:-w+0.8)],color:tint)
      root.addChild(edge)
    }
    return root
  }

  private func build(_ event: HaesolHit, reduced: Bool, technique: HaesolSkillEffect?) -> SKNode {
    let end = event.to.arenaPoint
    if let visual = HaesolCombatVisual(event: event, technique: technique) {
      return HaesolCombatSpriteNode(visual)
    }
    if event.kind == "knife", let technique {
      let blade = SKNode()
      for layer in HaesolKnifeFlight.layers(rank:technique.rank,flame:event.flame ?? true,reduced:reduced) {
        let sprite = SKSpriteNode(texture:HaesolCombatSprites.texture(sheet:layer.sheet,frame:layer.frame))
        sprite.size = CGSize(width:layer.width,height:layer.height)
        sprite.position = CGPoint(x:layer.x,y:-layer.y)
        sprite.zRotation = -layer.angle
        sprite.alpha = layer.opacity
        blade.addChild(sprite)
      }
      return blade
    }
    let node = SKNode()
    let r = max(4, event.radius)
    node.position = end
    switch event.kind {
    case "fieldMagnet", "fieldChest":
      let magnet = event.kind == "fieldMagnet"
      node.addChild(ring(r, magnet ? ice : gold, 2))
      let reward = "수당 +\(HaesolFieldSupply.chestCoins)" + (event.damage > 0 ? " · 체력 +\(event.damage)" : "")
      let label = supplyLabel(magnet ? "자석 · 결정 흡수" : reward, size: 14)
      label.position.y = 43
      node.addChild(label)
    case "sunBeam", "sun":
      return HaesolSunriseVisual(event: event, atlas: HaesolCombatSprites.flareAtlas, reduced: reduced)
    case "level", "awakening":
      let tint: UIColor
      switch event.kind {
      case "awakening", "level": tint = gold
      default: tint = ice
      }
      node.addChild(ring(r, tint, 2.8))
      node.addChild(ring(r * 0.87, tint.withAlphaComponent(0.65), 1.2))
      if event.kind == "awakening" {
        burst(on: node, count: 6, radius: r, color: tint, seed: event.id)
      }
    case "eliteArrival", "bossArrival", "shutter":
      burst(on: node, count: reduced ? 4 : 9, radius: r, color: ember, seed: event.id)
      node.addChild(ring(r, ember, 2))
    case "escort":
      let tint = violet
      node.addChild(ring(r, tint, 1.6))
      let crest = ring(r * 0.73, tint.withAlphaComponent(0.65), 2, arc: .pi * 1.33)
      crest.zRotation = .pi / 4
      node.addChild(crest)
    default: break
    }
    return node
  }
}

@MainActor private final class FieldActor {
  let node = SKNode()
  private let figure: SKSpriteNode
  private var healthBar: SKSpriteNode?
  private let height: CGFloat
  private let idleTexture: SKTexture
  private let idleSize: CGSize
  private let frames: [SKTexture]
  private var displayed: Int?
  private var facingScale: CGFloat = 1
  private var motion: HaesolActorMotion
  private let cycle: Double
  init(texture: SKTexture, frames: [SKTexture], height: CGFloat, accent: UIColor?, hero: Bool, stepOffset: Double) {
    self.height = height
    self.frames = frames
    idleTexture = texture
    cycle = HaesolActorMotion.cycleDistance(height: Double(height), hero: hero)
    motion = HaesolActorMotion(offset: stepOffset, hero: hero)
    let size = texture.size()
    idleSize = CGSize(width: height * size.width / max(1, size.height), height: height)
    figure = SKSpriteNode(texture: texture, size: idleSize)
    let shadow = SKShapeNode(ellipseOf: CGSize(width: height * 0.44, height: height * 0.12))
    shadow.fillColor = UIColor.black.withAlphaComponent(0.47)
    shadow.strokeColor = accent?.withAlphaComponent(0.8) ?? .clear
    shadow.lineWidth = 1
    node.addChild(shadow)
    figure.anchorPoint = CGPoint(x: 0.5, y: 0.025)
    figure.zPosition = 1
    node.addChild(figure)
    display(nil)
  }
  func place(_ point: CGPoint, facing: CGFloat, time: Double, stepping: Bool, reduced: Bool = false) {
    node.position = point
    node.zPosition = 100 - point.y
    if abs(facing) > 0.04 { facingScale = facing > 0 ? 1 : -1 }
    motion.moved(to: HaesolPoint(x: point.x, y: point.y), time: time, cycle: cycle, stepping: stepping)
    display(motion.frame(at: time, reduced: reduced))
  }
  func recoil(_ hit: HaesolHit?, reduced: Bool) {
    let amount = HaesolActorMotion.recoil(hit, reduced: reduced)
    figure.position = CGPoint(x: 5 * amount, y: 2 * abs(amount))
    figure.zRotation = -0.11 * amount
  }
  func supportPose(_ role: HaesolCompanion, action: HaesolHit?, reduced: Bool) {
    figure.position = .zero
    figure.zRotation = 0
    guard let action else { return }
    let pose = role.supportPose(action: action,reduced: reduced)
    display(nil)
    if pose.usesActionArt {
      let texture = role == .warrior ? HaesolCombatSprites.shieldPose : HaesolCombatSprites.bowPose
      let size = texture.size()
      let artHeight = height * HaesolCompanion.actionArtHeightFactor
      figure.texture = texture
      figure.size = CGSize(width:artHeight*size.width/max(1,size.height),height:artHeight)
      figure.anchorPoint = CGPoint(x:0.5,y:0.025)
      // place가 다음 틱에 선택하는 걷기 또는 정지 그림을 복구하게 한다.
      displayed = -2
    }
    figure.xScale = -pose.facing
    figure.position = CGPoint(x:pose.offset.x,y:-pose.offset.y)
    figure.zRotation = -pose.rotation
  }
  private func display(_ activeFrame: Int?) {
    figure.xScale = facingScale
    // 해솔은 정지와 동작 줄이기에서도 같은 검을 든 회수 자세로 선다.
    let index = activeFrame ?? (frames.count > motion.walkFrameCount ? frames.indices.last : nil)
    guard displayed != index else { return }
    displayed = index
    if let index, frames.indices.contains(index) {
      figure.texture = frames[index]
      figure.size = CGSize(width: height * 512 / 210, height: height * 256 / 210)
      figure.anchorPoint = CGPoint(x: 220.0 / 512, y: 21.0 / 256)
    } else {
      figure.texture = idleTexture
      figure.size = idleSize
      figure.anchorPoint = CGPoint(x: 0.5, y: 0.025)
    }
  }
  func health(_ fraction: Double) {
    if healthBar == nil {
      let width = min(56, max(18, height * 0.48))
      let back = SKSpriteNode(
        color: UIColor(white: 0.06, alpha: 0.92), size: CGSize(width: width, height: 4))
      back.position.y = -(height * 0.06 + 3)
      back.zPosition = 2
      node.addChild(back)
      let fill = SKSpriteNode(
        color: UIColor(red: 0.98, green: 0.38, blue: 0.27, alpha: 1),
        size: CGSize(width: width - 2, height: 2))
      fill.anchorPoint = CGPoint(x: 0, y: 0.5)
      fill.position.x = 1 - width / 2
      fill.zPosition = 1
      back.addChild(fill)
      healthBar = fill
    }
    let remaining = CGFloat(max(0, min(1, fraction)))
    if let healthBar, healthBar.xScale != remaining { healthBar.xScale = remaining }
  }
}
