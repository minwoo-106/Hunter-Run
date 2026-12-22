import SpriteKit
import UIKit

extension StageHue {
    var tint: UIColor { HaesolStagePainter.colors[rawValue] }
}

/// 지면광과 입자 풀을 재사용한다. 모든 시간값은 전투 프레임에서 받는다.
@MainActor final class HaesolStagePainter {
    nonisolated static let colors: [UIColor] = (0..<8).map { index in
        let rgb = StageHue(rawValue:index)!.rgb
        return UIColor(red:rgb[0],green:rgb[1],blue:rgb[2],alpha:1)
    }
    private var pool = [SKSpriteNode]()
    private let cells: [SKTexture] = {
        let atlas = SKTexture(imageNamed:"HSAtmosphere")
        return (0..<64).map { index in
            SKTexture(rect:CGRect(x:Double(index%8)/8,y:Double(7-index/8)/8,width:0.125,height:0.125),in:atlas)
        }
    }()
    private let terrain: [SKTexture] = {
        let atlas = SKTexture(imageNamed:"HSImpactTerrain")
        return (0..<64).map { i in
            SKTexture(rect:CGRect(x:Double(i%8)/8,y:Double(7-i/8)/8,width:0.125,height:0.125),in:atlas)
        }
    }()
    private let depth: [SKTexture] = {
        let atlas = SKTexture(imageNamed:"HSDepth")
        return (0..<28).map { i in
            SKTexture(rect:CGRect(x:Double(i%4)/4,y:Double(6-i/4)/7,width:0.25,height:1.0/7),in:atlas)
        }
    }()
    func render(_ stage:HaesolAtmosphere, impacts:[HaesolImpactTile], scenery:[DepthSprite], in world:SKNode) {
        var index = 0
        func sprite(_ p:HaesolPoint,_ w:Double,_ h:Double,_ a:Double,_ power:Double,_ z:CGFloat) -> SKSpriteNode {
            if pool.count == index { pool.append(SKSpriteNode()) }
            let node = pool[index]
            if node.parent == nil { world.addChild(node) }
            node.isHidden = false
            node.zPosition = z
            node.position = CGPoint(x:p.x,y:-p.y)
            node.zRotation = -a
            node.size = CGSize(width:w,height:h)
            node.alpha = min(1,power)
            index += 1
            return node
        }
        let phase = Int(stage.time*18)%8
        func draw(_ layer:Int,_ p:HaesolPoint,_ w:Double,_ h:Double,_ a:Double,_ power:Double,_ hue:StageHue,_ z:CGFloat) {
            let node = sprite(p,w,h,a,power,z)
            node.texture = cells[layer*8+(layer == 4 ? 0 : (phase+index-1)%8)]
            node.color = layer == 4 ? .black : hue.tint
            node.colorBlendFactor = 1
            node.blendMode = layer == 4 || layer == 2 ? .alpha : .add
        }
        for l in stage.lamps {
            draw(0,l.p,l.radius*2.15,l.radius*1.65,0,l.power*0.48,l.hue,-74)
            if stage.wet {
                draw(6,l.p.offset(0,l.radius*0.43),l.radius*0.78,l.radius*1.35,0,l.power*0.55,l.hue,-72)
            }
        }
        for m in stage.marks {
            draw(m.shape.rawValue,m.p,m.width,m.height,m.angle,m.opacity,m.hue,m.ground ? -84 : 3910)
        }
        for m in impacts {
            let z: CGFloat = m.ground ? (m.luminous ? -79 : -81) : 3915
            let node = sprite(m.p,m.w,m.h,m.angle,m.opacity,z)
            node.texture = terrain[m.cell]
            node.colorBlendFactor = 0
            node.blendMode = m.luminous ? .add : .alpha
        }
        for m in scenery {
            let node = sprite(m.p,m.w,m.h,m.angle,m.opacity,CGFloat(m.z))
            node.texture = depth[m.cell]
            node.colorBlendFactor = 0
            node.blendMode = m.additive ? .add : .alpha
        }
        for i in index..<pool.count { pool[i].isHidden = true }
    }
}
