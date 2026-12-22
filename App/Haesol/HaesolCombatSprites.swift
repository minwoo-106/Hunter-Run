import SpriteKit

@MainActor enum HaesolCombatSprites {
  private static let atlas = SKTexture(imageNamed: "HSCombatAtlas")
  private static let frames: [[SKTexture]] = (0..<8).map { row in
    (0..<6).map { column in
      // 이미지의 첫 행은 위쪽, SpriteKit의 좌표 원점은 왼쪽 아래에 있다.
      let region = CGRect(x: CGFloat(column) / 6, y: CGFloat(7 - row) / 8,
                          width: 1.0 / 6, height: 1.0 / 8)
      let texture = SKTexture(rect: region, in: atlas)
      texture.filteringMode = .linear
      return texture
    }
  }

  private static let solarAtlas = SKTexture(imageNamed: "HSSolarCombat")
  private static let solarFrames = (0..<9).map { index in
    let rect = CGRect(x: CGFloat(index % 3) / 3, y: CGFloat(2 - index / 3) / 3, width: 1.0/3, height: 1.0/3)
    let cell = SKTexture(rect: rect, in: solarAtlas)
    cell.filteringMode = .linear
    return cell
  }
  private static let waveAtlas = SKTexture(imageNamed: "HSSolarWaveMotion")
  private static let waveFrames: [[SKTexture]] = (0..<6).map { row in
    (0..<5).map { column in
      let region = CGRect(x: CGFloat(column)/5, y: CGFloat(5-row)/6, width: 1.0/5, height: 1.0/6)
      let cell = SKTexture(rect: region, in: waveAtlas)
      cell.filteringMode = .linear
      return cell
    }
  }
  private static let forgeAtlas = SKTexture(imageNamed: "HSSkillForge")
  private static let forgeFrames: [[SKTexture]] = (0..<6).map { row in
    (0..<5).map { frame in
      let rect = CGRect(x:CGFloat(frame)/5, y:CGFloat(5-row)/6, width:1.0/5, height:1.0/6)
      let texture = SKTexture(rect:rect,in:forgeAtlas)
      texture.filteringMode = .linear
      return texture
    }
  }
  private static let signatureAtlas = SKTexture(imageNamed:"HSAwakeningSignature")
  private static let signatureFrames = (0..<2).map { row in
    (0..<5).map { frame in
      let rect = CGRect(x:CGFloat(frame)/5,y:CGFloat(1-row)/2,width:1.0/5,height:0.5)
      let texture = SKTexture(rect:rect,in:signatureAtlas)
      texture.filteringMode = .linear
      return texture
    }
  }
  private static let arsenalAtlas = SKTexture(imageNamed: "HSSolarArsenal")
  private static let pressureAtlas = SKTexture(imageNamed: "HSEmberPressure")
  private static let beastsAtlas = SKTexture(imageNamed: "HSSolarBeasts")
  private static let fieldAtlas = SKTexture(imageNamed: "HSSolarTwister")
  private static let supportAtlas = SKTexture(imageNamed: "HSPatrolSupport")
  private static let impactFieldAtlas = SKTexture(imageNamed:"HSImpactFieldFX")
  private static let impactFieldFrames: [SKTexture] = fourFrameRows(in:impactFieldAtlas,rows:2).flatMap { $0 }
  private static let cueAtlas = SKTexture(imageNamed:"HSCombatCues")
  private static let cueFrames = fourFrameRows(in:cueAtlas,rows:2).flatMap { $0 }
  private static let bossMaterials = grid(SKTexture(imageNamed:"HSBossArsenal"),columns:3,rows:6)
  private static let bossCrests = fourFrameRows(in:SKTexture(imageNamed:"HSBossCrests"),rows:4).flatMap { $0 }
  private static let bossStrikes = fourFrameRows(in:SKTexture(imageNamed:"HSBossStrikes"),rows:4).flatMap { $0 }
  static let shieldPose = SKTexture(imageNamed: "HSAllyWarriorAction")
  static let bowPose = SKTexture(imageNamed: "HSAllyArcherAction")
  private static let radiantAtlas = SKTexture(imageNamed: "HSRadiantCut")
  private static let radiantFrames: [SKTexture] = (0..<8).map { index in
    let rect = CGRect(x: 0, y: CGFloat(7-index)/8, width: 1, height: 1.0/8)
    let cell = SKTexture(rect: rect, in: radiantAtlas)
    cell.filteringMode = .linear
    return cell
  }
  static let flareAtlas = SKTexture(imageNamed: "HSFlareAtlas")
  private static let arsenalFrames = fourFrameRows(in: arsenalAtlas, rows: 9)
  private static let pressureFrames = fourFrameRows(in: pressureAtlas, rows: 2)
  private static let beastsFrames = fourFrameRows(in: beastsAtlas, rows: 4)
  private static let fieldFrames = fourFrameRows(in: fieldAtlas, rows: 2)
  private static let supportFrames = fourFrameRows(in: supportAtlas, rows: 8)
  // 원화 좌상단의 가느다란 광류에서 투명한 양옆만 덜어내고, 좌하단 화관은 전체를 보존한다.
  private static let sunlight = SKTexture(rect:CGRect(x:0.205,y:0.5,width:0.09,height:0.5),in:flareAtlas)
  private static let crown = SKTexture(rect:CGRect(x:0,y:0,width:0.5,height:0.5),in:flareAtlas)
  private static func fourFrameRows(in atlas: SKTexture, rows: Int) -> [[SKTexture]] {
    grid(atlas, columns:4, rows:rows)
  }
  private static func grid(_ atlas: SKTexture, columns: Int, rows: Int) -> [[SKTexture]] {
    (0..<rows).map { row in
      (0..<columns).map { column in
        let rect = CGRect(x: CGFloat(column)/CGFloat(columns), y: CGFloat(rows-1-row)/CGFloat(rows),
                          width: 1/CGFloat(columns), height: 1/CGFloat(rows))
        let cell = SKTexture(rect: rect, in: atlas)
        cell.filteringMode = .linear
        return cell
      }
    }
  }
  static func preload(flame: Bool, support: Bool) {
    var textures = [atlas, solarAtlas, waveAtlas, forgeAtlas, signatureAtlas, impactFieldAtlas, cueAtlas]
    if flame { textures.append(contentsOf: [arsenalAtlas, pressureAtlas, beastsAtlas, fieldAtlas, radiantAtlas]) }
    if support { textures.append(contentsOf: [supportAtlas, shieldPose, bowPose]) }
    SKTexture.preload(textures, withCompletionHandler: {})
  }
  // 실제로 발동한 기술만 한 번 분할한다. 12칸의 좌표계는 기존 네 칸짜리 행과 같다.
  private static var sunFrames: [Int:[SKTexture]] = [:]
  static func texture(sheet: Int, frame: Int) -> SKTexture {
    if sheet == HaesolBossVisual.materialSheet { return bossMaterials[frame/3][frame%3] }
    if sheet == HaesolBossVisual.crestSheet { return bossCrests[frame] }
    if sheet == HaesolBossVisual.strikeSheet { return bossStrikes[frame] }
    if sheet == HaesolCombatStamp.combatCueSheet { return cueFrames[frame] }
    if sheet == HaesolCombatStamp.impactFieldSheet { return impactFieldFrames[frame] }
    if sheet < frames.count { return frames[sheet][frame] }
    if sheet < 17 { return solarFrames[sheet - frames.count] }
    if sheet < 23 { return waveFrames[sheet-17][min(4,frame)] }
    if sheet < 29 { return forgeFrames[sheet-23][min(4,frame)] }
    if sheet < 31 { return signatureFrames[sheet-29][min(4,frame)] }
    if sheet < 40 { return arsenalFrames[sheet-31][min(3,frame)] }
    if sheet < 42 { return pressureFrames[sheet-40][min(3,frame)] }
    if sheet < 46 { return beastsFrames[sheet-42][min(3,frame)] }
    if sheet < 48 { return fieldFrames[sheet-46][min(3,frame)] }
    if sheet < 50 { return sheet == 48 ? sunlight : crown }
    if sheet == 58 { return radiantFrames[frame] }
    if let art = HaesolSolarSheet(rawValue:sheet) {
      if let cells = sunFrames[sheet] { return cells[frame] }
      let cells = fourFrameRows(in:SKTexture(imageNamed:art.asset),rows:3).flatMap { $0 }
      sunFrames[sheet] = cells
      return cells[frame]
    }
    return supportFrames[sheet-50][min(3,frame)]
  }
}

@MainActor final class HaesolCombatSpriteNode: SKNode {
  private var animation: HaesolCombatVisual
  private var layers: [SKSpriteNode] = []
  private var clippedLayers: SKCropNode?
  private var warningGround: SKSpriteNode?
  private var warningStrength: CGFloat = 1
  private static var footprintTextures: [Double:(mask:SKTexture, earth:SKTexture)] = [:]

  init(_ animation: HaesolCombatVisual, bossEvent: HaesolHit? = nil) {
    self.animation = animation
    super.init()
    if let event = bossEvent { prepareFootprint(event) }
  }
  required init?(coder: NSCoder) { return nil }

  // 예고 바닥은 엔진의 바깥·안쪽 반경을 그대로 쓴다. 중앙이 안전한 기술은
  // 필살 원화의 불투명한 부분까지 잘라내어 빈 공간을 끝까지 볼 수 있게 한다.
  private static func footprint(ratio:Double) -> (mask:SKTexture,earth:SKTexture) {
    if let cached = footprintTextures[ratio] { return cached }
    let size = CGSize(width:192,height:192)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size:size,format:format)
    func footprint(_ g:CGContext) {
      let rect = CGRect(origin:.zero,size:size)
      g.addEllipse(in:rect)
      if ratio > 0 {
        let inset = 96 * (1-CGFloat(ratio))
        g.addEllipse(in:rect.insetBy(dx:inset,dy:inset))
      }
    }
    let mask = renderer.image { ctx in
      footprint(ctx.cgContext)
      ctx.cgContext.setFillColor(UIColor.white.cgColor)
      ctx.cgContext.drawPath(using:.eoFill)
    }
    let earth = renderer.image { ctx in
      let g = ctx.cgContext
      footprint(g)
      g.clip(using:.evenOdd)
      let colors = [UIColor(red:226/255,green:24/255,blue:59/255,alpha:0.57).cgColor,
                    UIColor(red:211/255,green:18/255,blue:51/255,alpha:0.52).cgColor,
                    UIColor(red:194/255,green:12/255,blue:43/255,alpha:0.39).cgColor,
                    UIColor(red:179/255,green:10/255,blue:40/255,alpha:0.13).cgColor]
      if let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,0.40,0.78,1]) {
        let center = CGPoint(x:96,y:96)
        g.drawRadialGradient(gradient,startCenter:center,startRadius:96*CGFloat(ratio),endCenter:center,endRadius:96,options:[])
      }
    }
    let textures = (mask:SKTexture(image:mask),earth:SKTexture(image:earth))
    Self.footprintTextures[ratio] = textures
    return textures
  }

  static func redWarning(radius:Double, inner:Double = 0) -> SKSpriteNode {
    let ratio = min(1,max(0,inner/radius))
    let ground = SKSpriteNode(texture:footprint(ratio:ratio).earth)
    ground.size = CGSize(width:2*radius,height:2*radius)
    return ground
  }

  private func prepareFootprint(_ event: HaesolHit) {
    let warning = event.kind == "bossTell"
    let inner = event.bossInnerRadius ?? 0
    guard event.radius > 0, warning || inner > 0 else { return }
    let position = CGPoint(x:event.to.x,y:-event.to.y)
    if warning {
      let ground = Self.redWarning(radius:event.radius,inner:inner)
      ground.position = position
      warningStrength = event.bossUltimate == true ? 1 : 0.88
      warningGround = ground
      ground.zPosition = -1
      addChild(ground)
    }
    if inner > 0 {
      let mask = SKSpriteNode(texture:Self.footprint(ratio:min(1,inner/event.radius)).mask)
      mask.size = CGSize(width:2*event.radius,height:2*event.radius)
      mask.position = position
      let crop = SKCropNode()
      crop.maskNode = mask
      addChild(crop)
      clippedLayers = crop
    }
  }

  /// 귀환 중인 불덩이, 소환수, 적에게 묶인 실은 최신 위치를 받는다.
  func updatePath(from:HaesolPoint,to:HaesolPoint) { animation.updatePath(from:from,to:to) }

  func sample(progress: Double, reduced: Bool) {
    warningGround?.alpha = warningStrength * (reduced ? 0.94 : 0.72 + 0.28 * CGFloat(progress))
    let stamps = animation.render(progress: progress, reduced: reduced)
    while layers.count < stamps.count {
      let sprite = SKSpriteNode()
      sprite.zPosition = CGFloat(layers.count) * 0.01
      let parent: SKNode = clippedLayers ?? self
      parent.addChild(sprite)
      layers.append(sprite)
    }
    for (index, sprite) in layers.enumerated() {
      sprite.isHidden = index >= stamps.count
      guard !sprite.isHidden else { continue }
      let stamp = stamps[index]
      let bossArt = (HaesolBossVisual.materialSheet...HaesolBossVisual.strikeSheet).contains(stamp.sheet)
      sprite.zPosition = CGFloat(index)*0.01 + (stamp.foreground == true && !bossArt ? 3750 : 0)
      sprite.texture = HaesolCombatSprites.texture(sheet: stamp.sheet, frame: stamp.frame)
      sprite.size = CGSize(width: stamp.width, height: stamp.height)
      sprite.xScale = stamp.mirrored == true ? -1 : 1
      sprite.position = CGPoint(x: stamp.x, y: -stamp.y)
      sprite.zRotation = -stamp.angle
      sprite.alpha = stamp.opacity
      let fireBed = stamp.sheet == HaesolSolarSheet.cyclone.rawValue || stamp.sheet == HaesolSolarSheet.cycloneLift.rawValue
      if fireBed || bossArt || stamp.sheet == HaesolCombatStamp.impactFieldSheet || stamp.sheet == HaesolCombatStamp.combatCueSheet {
        // 그을음과 검날의 어두운 부분을 보존해 밝은 바닥에서도 윤곽이 보인다.
        sprite.blendMode = .alpha
        sprite.colorBlendFactor = 0
      } else if stamp.sheet >= HaesolSolarSheet.steel.rawValue {
        sprite.blendMode = .add
        sprite.colorBlendFactor = 0
      } else if stamp.whiteHeat == true {
        sprite.blendMode = .add
        sprite.color = .white
        sprite.colorBlendFactor = 0.58
      } else if sprite.blendMode == .add {
        sprite.blendMode = .alpha
        sprite.colorBlendFactor = 0
      }
    }
  }
}
