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
      field.readOptions()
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
      guard view.bounds.width > 1, view.bounds.height > 1 else { return }
      runtime.tick(dt, viewport: field.viewport(view.bounds.size, reduced: reduced))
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
  private let life = SKSpriteNode(color:.black,size:CGSize(width:56,height:7))
  private let fill = SKSpriteNode(color:.systemMint,size:CGSize(width:52,height:3))
  private let feather = SKSpriteNode()
  private var indicators: [String:SKNode] = [:]
  private var landmark: SKSpriteNode?
  private var stationNodes: [Int: SKSpriteNode] = [:]
  private var trapNodes: [HaesolFieldTrap.Kind: SKSpriteNode] = [:]
  private var fieldLayers: [SKSpriteNode] = []
  private var hostileCues: [Int:SKSpriteNode] = [:]
  private var effectOpacity: CGFloat = 0.85, allyOpacity: CGFloat = 0.65
  private let atmosphere = HaesolStagePainter()
  private var terrainFX = HaesolImpactTerrain()
  private var performance = HaesolPerformance()
  private let awakeningTitle = SKLabelNode(fontNamed:"AppleSDGothicNeo-Bold")
  private var lastForms = [String:String]()
  private var shakeEnabled = true, bars = 1
  func readOptions() {
    let d = UserDefaults.standard
    effectOpacity = CGFloat(d.object(forKey:"hs.cast") as? Double ?? 0.85)
    allyOpacity = CGFloat(d.object(forKey:"hs.party") as? Double ?? 0.65)
    shakeEnabled = d.object(forKey:"hs.shake") as? Bool ?? true
    bars = d.object(forKey:"hs.bars") as? Int ?? 1
  }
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
  private var prizeNodes: [SKNode] = []
  private var tiles: [Int: SKTexture] = [:]
  private func tile(_ sheet: Int, _ cell: Int) -> SKTexture {
    let key = sheet * 16 + cell
    if let cached = tiles[key] { return cached }
    // 각 원화의 투명한 여백을 기준으로 구분한다. 원화는 위에서, SpriteKit은 아래에서 센다.
    let row = cell / 4, column = cell % 4
    let ys: [CGFloat]
    switch sheet {
    case 1: ys = [0, 313, 627, 933, 1254]
    case 2: ys = [0, 313, 614, 911, 1254]
    case 3: ys = [0, 313, 606, 897, 1254]
    case 4: ys = [0, 313, 627, 928, 1254]
    default: ys = [0, 313, 627, 940, 1254]
    }
    let xs: [CGFloat]
    switch (sheet, row) {
    case (1,1): xs = [0, 313, 625, 940, 1254]
    case (1,2): xs = [0, 313, 610, 940, 1254]
    case (1,3): xs = [0, 313, 612, 937, 1254]
    case (2,3): xs = [0, 313, 614, 930, 1254]
    case (3,0): xs = [0, 316, 627, 940, 1254]
    case (3,1): xs = [0, 313, 627, 946, 1254]
    case (3,2): xs = [0, 314, 627, 944, 1254]
    case (3,3): xs = [0, 313, 614, 933, 1254]
    case (4,1): xs = [0, 308, 627, 940, 1254]
    default: xs = [0, 313, 627, 940, 1254]
    }
    let rect = CGRect(x: xs[column] / 1254, y: 1 - ys[row + 1] / 1254,
                      width: (xs[column + 1] - xs[column]) / 1254, height: (ys[row + 1] - ys[row]) / 1254)
    let art = SKTexture(rect: rect, in: texture("HSInvasion" + String(sheet)))
    art.filteringMode = .linear
    tiles[key] = art
    return art
  }
  private var effects: [Int: SKNode] = [:]
  private var stageID = 0
  private var hasDistrictStreets = false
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
    performance = HaesolPerformance()
    terrainFX = HaesolImpactTerrain()
    lastForms = run.awakenings
    awakeningTitle.isHidden = true
    awakeningTitle.text = nil
    awakeningTitle.fontColor = gold
    awakeningTitle.fontSize = 21
    awakeningTitle.zPosition = 4015
    world.addChild(awakeningTitle)
    indicators.removeAll()
    landmark = nil
    stationNodes.removeAll()
    trapNodes.removeAll()
    fieldLayers.removeAll()
    hostileCues.removeAll()
    life.removeAllChildren()
    life.zPosition = 4020
    fill.anchorPoint = CGPoint(x:0,y:0.5)
    fill.position.x = -26
    life.addChild(fill)
    feather.size = CGSize(width:17,height:17)
    feather.position.x = 36
    life.addChild(feather)
    world.addChild(life)
    enemies.removeAll()
    props.removeAll()
    drops.removeAll()
    supplyNode = nil
    prizeNodes.removeAll()
    tiles.removeAll()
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
    feather.texture = tile(7,11)
    hasDistrictStreets = !run.roads.isEmpty
    addGround(run, chapter: stage.chapter)
    func placeSite(_ sheet: String, slot: Int, count: CGFloat, point: HaesolPoint,
                   label: String, hint: String) -> SKSpriteNode {
      let art = SKTexture(rect: CGRect(x: CGFloat(slot)/count, y: 0, width: 1/count, height: 1),
                          in: texture(sheet))
      let station = SKSpriteNode(texture: art, size: CGSize(width: 82, height: 76))
      station.position = point.arenaPoint
      station.zPosition = 97 + point.y
      let tip = supplyLabel(label, size: 12)
      tip.name = "label"
      tip.position.y = 45
      station.addChild(tip)
      let instruction = supplyLabel(hint, size: 11)
      instruction.name = "hint"
      instruction.position.y = -42
      station.addChild(instruction)
      world.addChild(station)
      return station
    }
    for site in run.stations ?? [] {
      stationNodes[site.kind.rawValue] = placeSite("HSFieldStations", slot: site.kind.rawValue, count: 3,
          point: site.point, label: site.kind.label, hint: site.kind.hint)
    }
    for trap in run.fieldDevices ?? [] {
      let node = placeSite("HSFieldTraps", slot: trap.kind.rawValue, count: 2,
          point: trap.point, label: trap.kind.label, hint: trap.kind.hint)
      trapNodes[trap.kind] = node
    }
    let age = stage.age
    actor = addActor("HSHunter\(age)", height: 68, accent: gold)
    for (i, threshold) in [3, 8, 14, 19].enumerated() where stageID >= threshold {
      let role = ["Warrior", "Archer", "Mage", "Cleric"][i]
      allies.append(addActor("HSAlly" + role, height: 64, accent: ice, stepOffset: Double(i + 1) / 5))
    }
    let center = HaesolPoint(x: run.worldWidth / 2, y: run.worldHeight / 2)
    let landmarkBuilding = run.terrain.filter { $0.kind == "building" }.min {
      $0.center.distance(to: center) < $1.center.distance(to: center)
    }?.id
    for item in run.terrain {
      let shutter = item.kind == "shutter"
      let districtBlock = item.kind == "wall" || item.kind == "building"
      let asset: String
      switch item.kind {
      case "building":
        asset = (item.id == landmarkBuilding ? "HSDistrictLandmark" : "HSDistrictRoof") + String(stage.chapter)
      case "wall": asset = "HSDistrictWall" + String(stage.chapter)
      case "shutter": asset = "HSPropShutter"
      default:
        let prop = stage.chapter >= 5 ? "Pillar" : ["Pillar","Road","Crates"][(item.id + stage.chapter) % 3]
        asset = "HSProp" + prop
      }
      let node = SKSpriteNode(texture:texture(asset))
      node.position = item.center.arenaPoint
      if shutter || districtBlock {
        node.size = CGSize(
          width: max(item.width, item.height), height: min(item.width, item.height) + (shutter ? 4 : 0))
        if item.width < item.height { node.zRotation = .pi / 2 }
      } else {
        node.size = CGSize(width: item.width, height: item.height)
      }
      node.zPosition = 100 + item.center.y + (districtBlock ? item.height/2 : 0)
      world.addChild(node)
      props[item.id] = node
      if shutter {
        let tip = supplyLabel("방호문 · 지나면 닫힘", size: 11)
        tip.name = "hint"
        tip.zRotation = -node.zRotation
        tip.position = item.width < item.height ? CGPoint(x: 0, y: 22) : CGPoint(x: 0, y: 24)
        node.addChild(tip)
      }
    }
  }

  private func addGround(_ run: HaesolBattle, chapter: Int) {
    if hasDistrictStreets {
      let ground = SKSpriteNode(texture: texture("HSDistrictGround" + String(chapter)),
                                size: CGSize(width: run.worldWidth, height: run.worldHeight))
      let orientation = HaesolDistrict.orientation(stage: run.stageID)
      ground.position = CGPoint(x: run.worldWidth / 2, y: -run.worldHeight / 2)
      ground.xScale = orientation.mirrorX ? -1 : 1
      ground.yScale = orientation.mirrorY ? -1 : 1
      ground.zPosition = -100
      world.addChild(ground)
      return
    }
    // 도로 정보가 없던 저장 전투는 처음 시작했을 때의 지면을 복원한다.
    let repeatSize = 254.0
    let cell = CGSize(width: repeatSize, height: repeatSize)
    let group = SKTileGroup(tileDefinition: SKTileDefinition(texture: texture("HSField" + String(chapter)), size: cell))
    let tiles = SKTileMapNode(tileSet: SKTileSet(tileGroups: [group]),
                              columns: Int(ceil(run.worldWidth / repeatSize)),
                              rows: Int(ceil(run.worldHeight / repeatSize)), tileSize: cell, fillWith: group)
    tiles.anchorPoint = CGPoint(x: 0, y: 1)
    tiles.zPosition = -100
    world.addChild(tiles)
    addGroundDetails(run, chapter: chapter)
  }

  private func addGroundDetails(_ run: HaesolBattle, chapter: Int) {
    guard let sheet = UIImage(named: "HSFieldDecals")?.cgImage else { return }
    // 원화 타일의 가장자리를 한 번만 부드럽게 합성해 바닥 문양 사이에 사각 경계가 생기지 않게 한다.
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: 384, height: 384)
    let brush = UIGraphicsImageRenderer(size: size, format: format)
    let colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor] as CFArray
    guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                    locations: [0, 0.68, 1]) else { return }
    let third = sheet.width / 3, center = CGPoint(x: size.width/2, y: size.height/2)
    let decals: [SKTexture] = (0..<3).compactMap { index in
      guard let patch = sheet.cropping(to: CGRect(x: index*third, y: 0, width: third, height: sheet.height))
      else { return nil }
      let flattened = brush.image { output in
        UIImage(cgImage: patch).draw(in: CGRect(origin: .zero, size: size))
        let cg = output.cgContext
        cg.setBlendMode(.destinationIn)
        cg.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                              endRadius: size.width/2, options: .drawsAfterEndLocation)
      }
      return SKTexture(image: flattened)
    }
    guard decals.count == 3 else { return }
    // 구획마다 같은 위치에서 같은 문양이 보이므로 중단한 전투를 이어도 길이 바뀌지 않는다.
    for row in 0..<4 {
      for col in 0..<6 {
        let salt = row*47 + col*31 + run.stageID*17
        let slot = chapter < 4 ? (col + row + run.stageID) % 2 : (salt.isMultiple(of: 3) ? 1 : 2)
        let extent = CGFloat(170 + salt % 115)
        let ground = SKSpriteNode(texture: decals[slot], size: CGSize(width: extent, height: extent*0.78))
        let x = run.worldWidth * (Double(col) + 0.55) / 6 + Double(salt % 125 - 58)
        let y = run.worldHeight * (Double(row) + 0.56) / 4 + Double((salt*13) % 139 - 64)
        ground.position = CGPoint(x:x,y:-y)
        ground.zPosition = -91
        ground.zRotation = slot == 0 ? (row.isMultiple(of:2) ? 0 : .pi/2) : CGFloat(salt%9 - 4)*0.14
        ground.alpha = 0.74
        world.addChild(ground)
      }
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
  func viewport(_ size: CGSize, reduced: Bool) -> HaesolViewport {
    HaesolViewport(size: size, reduced: reduced, shake: shakeEnabled)
  }

  func paint(_ run: HaesolBattle, in viewport: CGSize, reduced: Bool, aim: HaesolPoint?) {
    guard viewport.width > 1, viewport.height > 1 else { return }
    if run.stageID != stageID || hasDistrictStreets != (!run.roads.isEmpty) { setup(run) }
    if scene.size != viewport { scene.size = viewport }
    let sun = run.effects.last { $0.kind == "sun" }
    let windup = run.effects.last { $0.kind == "sunBeam" }
    let projection = self.viewport(viewport, reduced: reduced)
    let visible = projection.bounds(in: run)
    performance.sample(run.player,time:run.elapsed,age:HaesolCampaign.stages[stageID-1].age,events:run.effects,reduced:reduced)
    let light = HaesolAtmosphere.frame(run,visible:visible,pose:performance.pose,reduced:reduced,
                                      strength:Double(effectOpacity),party:Double(allyOpacity))
    let impacts = terrainFX.sample(run.effects,time:run.elapsed,visible:visible,reduced:reduced,
                                   strength:Double(effectOpacity))
    let site = run.tactics?.landmark
    let scenery = HaesolDepth.sample(light,chapter:(run.stageID-1)/6+1,player:run.player,
      terrain:run.terrain,rift:site?.kind == "rift" ? site?.point : nil,events:run.effects)
    atmosphere.render(light,impacts:impacts,scenery:scenery,in:world)
    let halfX = visible.width / 2, halfY = visible.height / 2
    camera.setScale(projection.scale)
    camera.position = CGPoint(x: visible.midX + (shakeEnabled ? light.kick.x : 0),
                              y: -visible.midY - (shakeEnabled ? light.kick.y : 0))
    shade.size = viewport
    let chargingShade = windup.map { (reduced ? 0.13 : 0.52) * sin((1 - $0.remaining / $0.lifetime) * 1.5) }
    let dispersingShade = sun.map { (reduced ? 0.08 : 0.27) * pow($0.remaining / $0.lifetime, 4) }
    shade.alpha = max(CGFloat(light.shade),chargingShade ?? dispersingShade ?? 0)
    for piece in run.terrain where piece.kind != "shutter" {
      guard let node = props[piece.id] else { continue }
      let spot = light.lighting(piece.center)
      node.color = spot.hue.tint
      node.colorBlendFactor = min(0.32,spot.power*0.31)
    }
    let bounds = CGRect(
      x: camera.position.x - halfX - 100, y: camera.position.y - halfY - 100,
      width: halfX * 2 + 200, height: halfY * 2 + 200)
    let player = run.player.arenaPoint
    life.position = CGPoint(x:player.x,y:player.y-8)
    if run.awakenings != lastForms {
      if let change = run.awakenings.first(where: { lastForms[$0.key] != $0.value }) {
        awakeningTitle.text = HaesolBattle.skillName(change.value,hasFlame:run.hasFlame)
      }
      lastForms = run.awakenings
    }
    if let e = run.effects.last(where: { $0.kind == "awakening" }), awakeningTitle.text != nil {
      let u = 1-e.remaining/e.lifetime
      awakeningTitle.isHidden = false
      awakeningTitle.alpha = min(1,(1-u)*5)
      awakeningTitle.position = CGPoint(x:player.x,y:player.y+85+(reduced ? 0 : 18*u))
    } else { awakeningTitle.isHidden = true }
    let ratio = max(0,min(1,run.hp/run.maxHP))
    fill.xScale = ratio
    fill.color = ratio < 0.25 ? .systemRed : ratio < 0.5 ? .systemYellow : .systemMint
    life.color = run.shielded ? .systemBlue : .black
    feather.isHidden = !run.canRevive
    updateGuidance(run,halfX:halfX,halfY:halfY)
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
    let advanced = run.elapsed != lastActorTime
    if advanced {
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
        ally.supportPose(role, action: action, time:run.elapsed, reduced: reduced)
        ally.illuminate(light, hit: nil)
      }
      lastPlayer = player
      lastActorTime = run.elapsed
    }
    actor?.recoil(run.effects.last { $0.kind == "hurt" }, reduced: reduced)
    actor?.perform(performance.pose,reduced:reduced)
    actor?.illuminate(light, hit:nil, heroFlash:performance.pose.flash)
    let crowded = run.enemies.lazy.filter { $0.position.squaredDistance(to:run.player) < 48*48 }.prefix(3).count >= 3
    let glare = light.lighting(run.player.offset(0,-28)).power
    let behindBoss = !reduced && run.enemies.contains {
      $0.major && abs($0.position.x-run.player.x) < $0.radius*1.6+10 &&
        abs($0.position.y-run.player.y-28) < $0.radius*2.1
    }
    let covered = behindBoss || impacts.contains { $0.opacity > 0.25 && $0.p.squaredDistance(to:run.player) < pow(0.42*$0.w+18,2) }
    actor?.protectOutline(crowded:crowded,glare:glare,covered:covered)
    var enemyHits = [Int: HaesolHit]()
    for effect in run.effects where effect.kind == "hit" {
      if let target = effect.targetID { enemyHits[target] = effect }
    }
    for piece in run.terrain where piece.kind == "shutter" {
      guard let node = props[piece.id] else { continue }
      node.alpha = piece.closed ? 1 : (piece.warning ? 0.92 : 0.56)
      node.color = piece.warning ? ember : .white
      node.colorBlendFactor = piece.warning ? 0.7 : 0
      if let tip = node.childNode(withName: "hint") as? SKLabelNode {
        let near = abs(piece.center.x-run.player.x) < 145 && abs(piece.center.y-run.player.y) < 105
        tip.isHidden = !near
        let state = piece.warning ? "곧 닫힘 · 통과하세요" : piece.closed ? "통로 차단 중" : "방호문 · 지나면 닫힘"
        if near && tip.attributedText?.string != state {
          tip.attributedText = supplyLabel(state, size:11).attributedText
        }
      }
    }
    for site in run.stations ?? [] {
      guard let node = stationNodes[site.kind.rawValue] else { continue }
      node.color = .black
      node.colorBlendFactor = site.spent ? 0.63 : 0
      let near = abs(site.point.x-run.player.x) < 186 && abs(site.point.y-run.player.y) < 148
      node.childNode(withName:"label")?.isHidden = !near
      if let tip = node.childNode(withName:"hint") as? SKLabelNode {
        tip.isHidden = !near
        let title = site.spent ? "사용 완료" : site.kind == .firstAid && run.hp >= run.maxHP
          ? "체력이 가득 찼어요" : site.kind.hint
        if near && tip.attributedText?.string != title { tip.attributedText = supplyLabel(title,size:11).attributedText }
      }
    }
    for trap in run.fieldDevices ?? [] {
      guard let node = trapNodes[trap.kind] else { continue }
      let remaining = (trap.endsAt ?? 0) - run.elapsed
      let active = remaining > 0
      node.color = .black
      node.colorBlendFactor = trap.endsAt != nil && !active ? 0.63 : 0
      let near = trap.point.squaredDistance(to: run.player) < 195 * 195
      node.childNode(withName:"label")?.isHidden = !near
      if let tip = node.childNode(withName:"hint") as? SKLabelNode {
        tip.isHidden = !near
        if near {
          let text = active ? "작동 중 · \(Int(ceil(remaining)))초" : trap.endsAt == nil ? trap.kind.hint : "사용 완료"
          if tip.attributedText?.string != text { tip.attributedText = supplyLabel(text,size:11).attributedText }
        }
      }
    }
    var visibleEnemies = Set<Int>()
    var piercedEnemies = Set<Int>()
    var telegraphs = Set<Int>()
    var activeCues = Set<Int>()
    let mapViewport = CGRect(x: bounds.minX, y: -bounds.maxY, width: bounds.width, height: bounds.height)
    for enemy in run.enemies {
      if let ground = HaesolRushWarning(enemy:enemy, time:run.elapsed, reduced:reduced, terrain:run.terrain),
         ground.intersects(mapViewport) {
        telegraphs.insert(enemy.id)
        let warning = warnings[enemy.id] ?? HaesolEnemyWarning(dust:texture("HSRushGround"))
        if warning.parent == nil {
          world.addChild(warning)
          warnings[enemy.id] = warning
        }
        warning.place(ground)
      }
      guard bounds.contains(enemy.position.arenaPoint) else { continue }
      if let cue = HaesolCombatVisual.enemyCues(enemy,time:run.elapsed,reduced:reduced).first {
        activeCues.insert(enemy.id)
        let node = hostileCues[enemy.id] ?? SKSpriteNode()
        if node.parent == nil {
          world.addChild(node)
          hostileCues[enemy.id] = node
        }
        node.texture = HaesolCombatSprites.texture(sheet:cue.sheet,frame:cue.frame)
        node.position = CGPoint(x:cue.x,y:-cue.y)
        node.zPosition = (enemy.packRush.map { run.elapsed >= $0.starts } == true) ? 90+enemy.position.y : 4027
        node.zRotation = -cue.angle
        node.size = CGSize(width:cue.width,height:cue.height)
        node.alpha = cue.opacity
      }
      visibleEnemies.insert(enemy.id)
      let previousX = enemies[enemy.id]?.node.position.x
      let item: FieldActor
      if let existing = enemies[enemy.id] {
        item = existing
      } else {
        if let species = enemy.species {
          item = FieldActor(texture: tile(species.sheet, species.tile), frames: [],
            height: enemy.radius * 3.1 + 10, accent: enemy.major ? gold : nil,
            hero: false, stepOffset: enemy.phase, gait: species.gait)
          world.addChild(item.node)
        } else {
          let suffix = [
            "wolf": "Wolf", "scout": "Scout", "guard": "Guard", "mage": "Mage",
            "elite": "Elite", "boss": "Boss",
          ][enemy.kind] ?? "Wolf"
          item = addActor("HSEnemy" + suffix, height: enemy.radius * 2.75 + 9,
                          stepOffset: Double(enemy.id % 13) / 13)
        }
        enemies[enemy.id] = item
      }
      // 왼쪽을 보는 원화다. 측면 부대와 유인된 적도 실제 움직임을 향해 걸어야 한다.
      let aim = enemy.bossCastTarget ?? enemy.warningTarget
      let facing = aim.map { enemy.position.x - $0.x }
        ?? previousX.map { Double($0) - enemy.position.x } ?? (enemy.position.x - run.player.x)
      let impact = enemyHits[enemy.id]
      let caught = !reduced && impact.map { $0.lifetime-$0.remaining < 0.043 } == true
      if advanced || previousX == nil || reduced {
        item.place(
          enemy.position.arenaPoint, facing: facing,
          time: run.elapsed + Double(enemy.id % 11),
          stepping: !reduced && aim == nil && enemy.stunnedUntil <= run.elapsed, reduced: reduced, hold:caught)
      }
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
      item.enemyPose(enemy, effects:run.effects, time:run.elapsed, reduced:reduced)
      item.illuminate(light, hit: enemyHits[enemy.id])
      let show = enemy.major || bars == 0 || (bars == 1 && run.elapsed - (enemy.hitAt ?? -5) < 0.85)
      let color: UIColor = enemy.kind == "elite" ? .systemPurple : enemy.major ? .systemOrange : .systemRed
      item.health(enemy.maxHP > 0 ? enemy.hp / enemy.maxHP : 0, visible: show, color: color)
    }
    for id in enemies.keys.filter({ !visibleEnemies.contains($0) }) {
      enemies.removeValue(forKey: id)?.node.removeFromParent()
    }
    Self.removeMissing(&warnings, keeping: telegraphs)
    Self.removeMissing(&hostileCues, keeping: activeCues)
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
    while prizeNodes.count > run.prizes.count { prizeNodes.removeLast().removeFromParent() }
    for (index, prize) in run.prizes.enumerated() {
      if index == prizeNodes.count || prizeNodes[index].name != prize.kind.rawValue {
        if index < prizeNodes.count { prizeNodes.remove(at: index).removeFromParent() }
        let marker = makeSupplyMarker(prize.kind)
        world.addChild(marker)
        prizeNodes.insert(marker, at: index)
      }
      prizeNodes[index].position = prize.position.arenaPoint
    }
    drawFieldLayers(run, visible:visible, reduced:reduced)
    var liveEffects = Set<Int>()
    var visibleSparks = 0
    for event in run.effects.reversed() {
      // 장치와 지형 효과는 전투 시간이 멈춰도 같은 모양을 유지하는 공통 지면 렌더러가 맡는다.
      if ["shutter","riftOpen","riftSeal","relicDrop"].contains(event.kind) { continue }
      let a = event.from.arenaPoint
      let followsPlayer = event.kind == "allyHeal" || event.kind == "level" || event.kind == "escort"
      let effectTarget = followsPlayer ? run.player : event.to
      let b = effectTarget.arenaPoint
      let span = CGRect(
        x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x) + 1, height: abs(a.y - b.y) + 1)
      let margin: Double
      switch event.kind {
      case "bossTell": margin = max(event.bossBeat == 0 ? 300 : 0,event.radius*2)
      case "bossImpact": margin = event.radius*5.4
      case "scabbard","breakout": margin = max(70, event.radius * 4)
      case "thread","level","escort","hostileBolt": margin = max(85,event.radius*2)
      case "hit","kill","break": margin = event.swordWaveContact == true ? max(64,event.radius) : event.radius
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
        case "dangerZone","hostileBolt","bossTell": node.zPosition = 4025
        case "bossImpact": node.zPosition = 3920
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
        if followsPlayer || event.kind == "solarReturn" || event.kind == "lure" || event.kind == "ripple" || event.knotAnchorID != nil {
          combat.updatePath(from:event.from,to:effectTarget)
        }
        combat.sample(progress: progress, reduced: reduced)
        if !["slam","mark","solarDrop","shot","hostileBolt","bossTell","bossImpact"].contains(event.kind) {
          node.alpha = event.kind.hasPrefix("ally") ? allyOpacity : effectOpacity
        }
        continue
      }
      if event.kind == "knife" {
        if let pose = HaesolKnifeFlight.sample(event, reduced: reduced) {
          node.isHidden = false
          node.position = pose.point.arenaPoint
          node.zRotation = -pose.heading
          node.alpha = effectOpacity
        } else {
          node.isHidden = true
        }
        continue
      }
      if let sunrise = node as? HaesolSunriseVisual {
        sunrise.sample(progress: progress, reduced: reduced)
        continue
      }
      if event.kind == "dangerZone" {
        node.alpha = reduced ? 0.94 : 0.72 + 0.28 * progress
        continue
      }
      if !reduced && ["frost","eruption","revive","bossArrival","eliteArrival"].contains(event.kind) {
        node.setScale(0.45 + 0.65 * min(1, progress * 3))
      }
      node.alpha = min(1, (1 - progress) * 2.2)
      if ["resonance", "awakening"]
        .contains(event.kind)
      {
        node.setScale(reduced ? 1 : 0.55 + 0.45 * progress)
      }
    }
    Self.removeMissing(&effects, keeping: liveEffects)
  }
  private static func removeMissing<Key: Hashable, T: SKNode>(_ nodes: inout [Key: T], keeping ids: Set<Key>) {
    for id in nodes.keys.filter({ !ids.contains($0) }) {
      nodes.removeValue(forKey: id)?.removeFromParent()
    }
  }

  private func drawFieldLayers(_ run: HaesolBattle, visible: CGRect, reduced: Bool) {
    let stamps = HaesolFieldVisual.sample(run, reduced:reduced, visible:visible)
    for (index, stamp) in stamps.enumerated() {
      if index == fieldLayers.count {
        let node = SKSpriteNode()
        fieldLayers.append(node)
        world.addChild(node)
      }
      let node = fieldLayers[index]
      node.isHidden = false
      node.texture = HaesolCombatSprites.texture(sheet:HaesolCombatStamp.impactFieldSheet,frame:stamp.cell)
      node.position = CGPoint(x:stamp.x,y:-stamp.y)
      node.size = CGSize(width:stamp.width,height:stamp.height)
      node.zRotation = -stamp.angle
      // 앞쪽 파편도 보급품 이름 및 위험 예고선보다 아래에 그린다.
      node.zPosition = CGFloat(stamp.foreground ? 2950 : 4) + CGFloat(index)*0.005
      node.alpha = CGFloat(stamp.opacity)*effectOpacity
    }
    for node in fieldLayers.dropFirst(stamps.count) { node.isHidden = true }
  }
  private func updateGuidance(_ run: HaesolBattle, halfX: CGFloat, halfY: CGFloat) {
    var live = Set<String>()
    var slots: [CGPoint] = []
    func pin(_ key: String, _ target: HaesolPoint, _ title: String, always: Bool = false) {
      let p = target.arenaPoint
      let dx = p.x - camera.position.x, dy = p.y - camera.position.y
      let inside = abs(dx) < halfX - 20 && abs(dy) < halfY - 20
      if inside && !always { return }
      let reach = min((halfX - 56)/max(abs(dx),1),(halfY - (dy > 0 ? 92 : 34))/max(abs(dy),1))
      let location = inside ? CGPoint(x:p.x,y:p.y+64) :
        CGPoint(x:camera.position.x + dx*reach,y:camera.position.y + dy*reach)
      if slots.contains(where: { abs($0.x-location.x)<74 && abs($0.y-location.y)<21 }) { return }
      slots.append(location)
      live.insert(key)
      let holder = indicators[key] ?? SKNode()
      if holder.parent == nil {
        let arrow = SKSpriteNode(color:.clear,size:.zero)
        let triangle = Self.polygon([CGPoint(x:6,y:0),CGPoint(x:-4,y:5),CGPoint(x:-4,y:-5)],color:gold)
        arrow.addChild(triangle)
        holder.addChild(arrow)
        holder.addChild(supplyLabel(title,size:12))
        holder.zPosition = 4035
        world.addChild(holder)
        indicators[key] = holder
      }
      holder.position = location
      let arrow = holder.children[0]
      arrow.position.y = inside ? -12 : 13
      arrow.zRotation = inside ? -.pi/2 : atan2(dy,dx)
    }
    if let boss = run.enemies.first(where:{ $0.kind == "boss" || $0.kind == "midboss" }) {
      pin("boss",boss.position,"보스")
    }
    if let id = run.tactics?.bountyID,let target = run.enemies.first(where:{ $0.id == id }) {
      pin("bounty",target.position,"현상금",always:true)
    }
    if let site = run.tactics?.landmark {
      if landmark?.name != site.kind {
        landmark?.removeFromParent()
        let tileID = ["curse":9,"rift":15,"heal":2,"freeze":13,"fury":10][site.kind] ?? 12
        let icon = SKSpriteNode(texture:tile(7,tileID))
        icon.name = site.kind
        icon.size = CGSize(width:54,height:54)
        icon.zPosition = 3010
        let title = supplyLabel(site.label + " · " + site.hint,size:12)
        title.position.y = -33
        icon.addChild(title)
        world.addChild(icon)
        landmark = icon
      }
      landmark?.position = site.point.arenaPoint
      pin(site.kind,site.point,site.label)
    } else { landmark?.removeFromParent(); landmark = nil }
    for item in run.prizes + [run.fieldSupply].compactMap({ $0 }) where [.stone,.vault,.revive,.chest,.heal,.magnet].contains(item.kind) {
      pin(item.kind.rawValue,item.position,item.kind.title)
    }
    if let site = run.stations?.filter({ !$0.spent }).min(by: {
      $0.point.squaredDistance(to: run.player) < $1.point.squaredDistance(to: run.player)
    }), site.point.squaredDistance(to: run.player) < 520*520 {
      pin("station-\(site.kind.rawValue)", site.point, site.kind.label)
    }
    if let trap = run.fieldDevices?.filter({ $0.endsAt == nil }).min(by: {
      $0.point.squaredDistance(to: run.player) < $1.point.squaredDistance(to: run.player)
    }), trap.point.squaredDistance(to: run.player) < 450 * 450 {
      pin("trap-\(trap.kind.rawValue)", trap.point, trap.kind.label)
    }
    Self.removeMissing(&indicators,keeping:live)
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
    let badge = SKSpriteNode(texture: tile(7, kind.tile))
    badge.name = kind.rawValue
    badge.size = CGSize(width: 39, height: 39)
    badge.zPosition = 3000
    let label = supplyLabel(kind.title, size: 11)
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
      return HaesolCombatSpriteNode(visual,bossEvent:event.bossSpeciesID == nil ? nil : event)
    }
    if event.kind == "knife", let technique {
      let blade = SKNode()
      if !reduced {
        let art: HaesolSolarSheet = (event.flame ?? true) ? .tail : .iceTail
        let wake = SKSpriteNode(texture:HaesolCombatSprites.texture(sheet:art.rawValue, frame:event.id % 12))
        wake.size = CGSize(width:90 + 5 * CGFloat(technique.rank),height:34)
        wake.anchorPoint = CGPoint(x:0.91,y:0.5)
        wake.position.x = -14
        wake.blendMode = .add
        blade.addChild(wake)
      }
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
    case "dangerZone":
      node.addChild(HaesolCombatSpriteNode.redWarning(radius:r))
    case "frost", "eruption", "revive", "bossArrival", "eliteArrival", "awakening":
      let cell: Int
      switch event.kind {
      case "frost": cell = 13
      case "eruption": cell = 14
      case "bossArrival", "eliteArrival": cell = 15
      default: cell = 12
      }
      let flare = SKSpriteNode(texture: tile(7, cell))
      flare.size = CGSize(width: r * 2.1, height: r * 2.1)
      flare.blendMode = .add
      node.addChild(flare)
      if !reduced { burst(on: node, count: 10, radius: r, color: cell == 13 ? ice : gold, seed: event.id) }
    case "fieldMagnet", "fieldChest":
      let magnet = event.kind == "fieldMagnet"
      let reward = "수당 +\(HaesolFieldSupply.chestCoins)" + (event.damage > 0 ? " · 체력 +\(event.damage)" : "")
      let label = supplyLabel(magnet ? "자석 · 결정 흡수" : reward, size: 14)
      label.position.y = 43
      node.addChild(label)
    case "sunBeam", "sun":
      return HaesolSunriseVisual(event: event, atlas: HaesolCombatSprites.flareAtlas, reduced: reduced)
    default: break
    }
    return node
  }
}

/// 정산과 저장은 먼저 완료하고 결과 화면의 빈 모서리에서만 짧게 마무리한다.
struct HaesolReturnPose: UIViewRepresentable {
  let age:Int
  let won:Bool
  func makeUIView(context:Context) -> SKView {
    let view = SKView()
    view.allowsTransparency = true
    view.backgroundColor = .clear
    view.preferredFramesPerSecond = 30
    let scene = SKScene(size:CGSize(width:162,height:112))
    scene.backgroundColor = .clear
    scene.scaleMode = .aspectFit
    let atlas = SKTexture(imageNamed:"HSMotion"+String(age))
    let frames = (0..<12).map { i in
      SKTexture(rect:CGRect(x:Double(i%4)/4,y:Double(2-i/4)/3,width:0.25,height:1.0/3),in:atlas)
    }
    let performer = FieldActor(texture:atlas,frames:frames,height:82,accent:nil,hero:true,stepOffset:0)
    performer.node.position = CGPoint(x:65,y:12)
    scene.addChild(performer.node)
    var motion = HaesolPerformance()
    let years = age, victory = won
    let pose = SKAction.customAction(withDuration:1.4) { _, elapsed in
      motion.sample(.zero,time:elapsed,age:years,events:[],reduced:false,ending:victory,progress:elapsed/1.4)
      performer.recoil(nil,reduced:false)
      performer.perform(motion.pose,reduced:false)
    }
    scene.run(.sequence([pose,.fadeOut(withDuration:0.26)])) { [weak view] in view?.presentScene(nil) }
    view.presentScene(scene)
    return view
  }
  func updateUIView(_ uiView:SKView,context:Context) {}
}

@MainActor private final class FieldActor {
  // 광원 방향에 따라 원화의 밝기 경사와 외곽을 읽는다. 주변광이 없는 배우는 기본 셰이더를 쓴다.
  private static let fireShader: SKShader = {
    let shader = SKShader(source: """
      void main() {
        vec4 base = SKDefaultShading();
        vec2 uv = v_tex_coord;
        vec2 unit = (uv - a_region.xy) / a_region.zw;
        vec2 stepUV = a_region.zw * 0.012;
        vec2 probe = clamp(uv + stepUV * a_fire.xy, a_region.xy + stepUV, a_region.xy + a_region.zw - stepUV);
        vec4 adjacent = texture2D(u_texture, probe);
        float value = dot(base.rgb, vec3(0.299,0.587,0.114));
        float crease = clamp(value - dot(adjacent.rgb, vec3(0.299,0.587,0.114)), 0.0, 0.45);
        float side = smoothstep(-0.28,0.74,dot((unit-0.5)*2.0,a_fire.xy));
        float relief = 0.08 + side * (0.26 + value*0.54) + crease*1.65;
        vec3 warm = a_tint.rgb * relief * a_fire.z;
        gl_FragColor = vec4(min(vec3(base.a),base.rgb + base.a*(warm + vec3(1.0,0.82,0.59)*a_fire.w)), base.a);
      }
      """)
    shader.attributes = ["a_region", "a_fire", "a_tint"].map { SKAttribute(name: $0, type: .vectorFloat4) }
    return shader
  }()
  let node = SKNode()
  private let figure: SKSpriteNode
  private var litTexture: SKTexture?
  private let shadow: SKShapeNode
  private var silhouette: SKSpriteNode?
  private var healthBar: SKSpriteNode?
  private let height: CGFloat
  private let idleTexture: SKTexture
  private let idleSize: CGSize
  private let frames: [SKTexture]
  private var displayed: Int?
  private var facingScale: CGFloat = 1
  private var motion: HaesolActorMotion
  private let cycle: Double
  private let gait: HaesolGait?
  private var stride: Double
  private var poseIndex: Int?
  private var lift: CGFloat = 0
  private static let poses: [[SKWarpGeometryGrid]] = HaesolGait.allCases.map { gait in
    (0..<12).map { frame in
      SKWarpGeometryGrid(columns: 8, rows: 5, destinationPositions: gait.vertices(frame: frame))
    }
  }
  init(texture: SKTexture, frames: [SKTexture], height: CGFloat, accent: UIColor?, hero: Bool, stepOffset: Double, gait: HaesolGait? = nil) {
    self.gait = gait
    stride = stepOffset
    self.height = height
    self.frames = frames
    idleTexture = texture
    cycle = HaesolActorMotion.cycleDistance(height: Double(height), hero: hero)
    motion = HaesolActorMotion(offset: stepOffset, hero: hero)
    let size = texture.size()
    idleSize = CGSize(width: height * size.width / max(1, size.height), height: height)
    figure = SKSpriteNode(texture: texture, size: idleSize)
    shadow = SKShapeNode(ellipseOf: CGSize(width: height * 0.44, height: height * 0.12))
    shadow.fillColor = UIColor.black.withAlphaComponent(0.47)
    shadow.strokeColor = accent?.withAlphaComponent(0.8) ?? .clear
    shadow.lineWidth = 1
    node.addChild(shadow)
    figure.anchorPoint = CGPoint(x: 0.5, y: 0.025)
    figure.zPosition = 1
    node.addChild(figure)
    display(nil)
  }
  func place(_ point: CGPoint, facing: CGFloat, time: Double, stepping: Bool, reduced: Bool = false, hold:Bool = false) {
    let distance = hypot(point.x - node.position.x, point.y - node.position.y)
    node.position = point
    node.zPosition = 100 - point.y
    if hold { return }
    if abs(facing) > 0.04 { facingScale = facing > 0 ? 1 : -1 }
    if let gait {
      figure.xScale = facingScale
      if stepping && !reduced && distance > 0.01 && distance < 90 {
        stride = (stride + Double(distance) / gait.stride * 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
        let frame = Int(stride * 6 / .pi) % 12
        if poseIndex != frame {
          figure.warpGeometry = Self.poses[gait.rawValue][frame]
          poseIndex = frame
        }
        lift = height * gait.lift(phase: stride)
      } else if poseIndex != nil {
        figure.warpGeometry = nil
        poseIndex = nil
        lift = 0
      }
      return
    }
    motion.moved(to: HaesolPoint(x: point.x, y: point.y), time: time, cycle: cycle, stepping: stepping)
    display(motion.frame(at: time, reduced: reduced))
  }
  func recoil(_ hit: HaesolHit?, reduced: Bool) {
    let amount = HaesolActorMotion.recoil(hit, reduced: reduced)
    figure.position = CGPoint(x: 5 * amount, y: lift + 2 * abs(amount))
    figure.zRotation = -0.11 * amount
  }
  // 몬스터와 화염이 덮여도 해솔의 발 위치를 잃지 않게 한다. 적의 예고와 체력바보다 아래다.
  func protectOutline(crowded:Bool,glare:Double,covered:Bool) {
    guard covered || crowded || glare > 0.28 else { silhouette?.isHidden = true; return }
    let top = silhouette ?? SKSpriteNode()
    if top.parent == nil {
      node.addChild(top)
      silhouette = top
      top.color = UIColor(red:1,green:0.79,blue:0.42,alpha:1)
      top.colorBlendFactor = 0.1
    }
    top.isHidden = false
    top.texture = figure.texture
    top.anchorPoint = figure.anchorPoint
    top.xScale = 1
    top.size = CGSize(width:abs(figure.size.width),height:figure.size.height)
    top.xScale = figure.xScale
    top.position = figure.position
    top.zRotation = figure.zRotation
    top.warpGeometry = figure.warpGeometry
    top.zPosition = 4010-node.zPosition
    top.alpha = covered ? 0.96 : min(0.83,(crowded ? 0.55 : 0)+0.68*max(0,glare-0.28))
  }
  private static let kneelFrames: [SKTexture] = {
    let atlas = SKTexture(imageNamed:"HSKneel")
    return (0..<9).map { index in
      SKTexture(rect:CGRect(x:CGFloat(index%3)/3,y:CGFloat(2-index/3)/3,width:1.0/3,height:1.0/3),in:atlas)
    }
  }()
  func perform(_ pose:HeroPose, reduced:Bool) {
    facingScale = pose.facing
    if let cell = pose.kneel {
      let side = height*0.98
      figure.texture = Self.kneelFrames[cell]
      figure.size = CGSize(width:side,height:side)
      figure.anchorPoint = CGPoint(x:0.47,y:cell/3 == 1 ? 0.067 : 0.035)
      figure.zRotation = -pose.angle*pose.facing
      figure.warpGeometry = nil
      displayed = -2
      return
    }
    display(pose.frame)
    figure.zRotation -= pose.angle*pose.facing
    figure.position.y += pose.lift
    if reduced { figure.warpGeometry = nil; return }
    var grid = [SIMD2<Float>]()
    grid.reserveCapacity(153)
    for y in 0...8 {
      for x in 0...16 { grid.append(pose.vertex(x:Double(x)/16,y:Double(y)/8)) }
    }
    figure.warpGeometry = SKWarpGeometryGrid(columns:16,rows:8,destinationPositions:grid)
  }
  func enemyPose(_ enemy:HaesolEnemy,effects:[HaesolHit],time:Double,reduced:Bool) {
    guard !reduced else { return }
    if enemy.major, let cast = effects.last(where: {
      $0.targetID == enemy.id && ($0.kind == "bossTell" || $0.kind == "bossImpact")
    }) {
      let progress = 1-cast.remaining/cast.lifetime
      let pull = cast.kind == "bossTell" ? -sin(progress*1.57) : 1.4*pow(1-progress,3)
      figure.zRotation += pull*facingScale*0.115
      figure.position.x -= pull*facingScale*height*0.08
      figure.position.y += abs(pull)*height*0.055
    } else if enemy.warningTarget != nil {
      figure.zRotation -= 0.1*facingScale
      figure.position.y += 1.5*sin(time*12)
    } else if enemy.packRush != nil || enemy.chargeUntil > time {
      figure.zRotation += 0.14*facingScale
    } else if gait == .flight || gait == .hover {
      figure.position.y += height*0.05*sin(time*4+Double(enemy.id%9))
    }
  }
  func illuminate(_ light:HaesolAtmosphere, hit:HaesolHit?, heroFlash:Double = 0) {
    let point = HaesolPoint(x:node.position.x,y:-node.position.y-height*0.42)
    let sample = light.lighting(point)
    let flash = light.reduced ? 0 : (hit.map { max(0,1-($0.lifetime-$0.remaining)/0.11)*0.36 } ?? heroFlash)*light.strength
    shadow.position = CGPoint(x:-sample.dx*sample.power*height*0.14,y:sample.dy*sample.power*height*0.07)
    shadow.xScale = 1+0.68*sample.power
    shadow.zRotation = atan2(-sample.dy*0.4,abs(sample.dx)+0.2)*(sample.dx >= 0 ? 1 : -1)*sample.power
    guard sample.power > 0.015 || flash > 0.01, let texture = figure.texture else {
      if figure.shader != nil { figure.shader = nil }
      return
    }
    if figure.shader == nil || texture !== litTexture {
      figure.shader = Self.fireShader
      let rect = texture.textureRect()
      figure.setValue(SKAttributeValue(vectorFloat4: SIMD4(Float(rect.minX),Float(rect.minY),Float(rect.width),Float(rect.height))), forAttribute: "a_region")
      litTexture = texture
    }
    let rgb = sample.hue.rgb
    figure.setValue(SKAttributeValue(vectorFloat4:SIMD4(Float(rgb[0]),Float(rgb[1]),Float(rgb[2]),1)),forAttribute:"a_tint")
    let facing = figure.xScale < 0 ? -1.0 : 1.0
    figure.setValue(SKAttributeValue(vectorFloat4: SIMD4(Float(sample.dx*facing),Float(-sample.dy),Float(sample.power),Float(flash))), forAttribute: "a_fire")
    if let hit {
      let force = max(0, 1 - (hit.lifetime-hit.remaining)/0.15)
      let dx = hit.to.x-hit.from.x, dy = hit.to.y-hit.from.y
      let length = max(1,hypot(dx,dy))
      figure.position.x += dx/length * 3.5 * force
      figure.position.y -= dy/length * 4.5 * force
    }
  }
  func supportPose(_ role: HaesolCompanion, action: HaesolHit?, time: Double, reduced: Bool) {
    figure.position = .zero
    figure.zRotation = 0
    guard let action else {
      if !reduced && motion.frame(at:time,reduced:false) == nil {
        let idle = role.idlePose(time:time)
        figure.position.y = -idle.offset.y
        figure.zRotation = -idle.rotation*facingScale
      }
      return
    }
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
  func health(_ fraction: Double, visible: Bool, color: UIColor) {
    healthBar?.parent?.isHidden = !visible
    guard visible else { return }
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
    healthBar?.color = color
    if let healthBar, healthBar.xScale != remaining { healthBar.xScale = remaining }
  }
}
