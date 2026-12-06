import SwiftUI

@MainActor struct HaesolBattleView: View {
    @ObservedObject var runtime: HaesolRuntime
    let reduced: Bool
    let settings: () -> Void
    let exit: () -> Void
    @State private var retreat = false
    @State private var stick = CGSize.zero
    @State private var stickOrigin: CGPoint?
    @GestureState private var dragging = false
    @State private var targeting = false
    @State private var cancellingSun = false
    private let gold = Color(red: 1, green: 0.76, blue: 0.36)

    var body: some View {
        GeometryReader { g in
            if let battle = runtime.battle {
                ZStack {
                    HaesolArena(runtime: runtime, reduceMotion: reduced).allowsHitTesting(false)
                    if !battle.paused && battle.cards.isEmpty {
                        if battle.hp < battle.maxHP * 0.15 {
                            RoundedRectangle(cornerRadius: 18).strokeBorder(Color.red.opacity(0.52),lineWidth:7)
                                .blur(radius:5).allowsHitTesting(false)
                        }
                        joystick
                            .frame(width: g.size.width * 0.5, height: g.size.height)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        VStack {
                            status(battle)
                            Spacer()
                            HStack(alignment: .bottom) {
                                if battle.elapsed < 12 {
                                    Text(battle.elapsed < 6 ? "화면 왼쪽을 누르고 끌어 이동하세요" : "푸른 결정은 경험치, 금화는 훈련 수당이에요")
                                        .font(.caption.bold()).padding(8).background(.black.opacity(0.72), in: Capsule())
                                        .frame(maxWidth: .infinity, alignment: .center).allowsHitTesting(false)
                                }
                                Spacer()
                                if battle.sunReady { sun(battle) }
                            }
                        }.padding(.horizontal, 12).padding(.vertical, 5)
                    }
                    if battle.paused { pausePanel }
                    else if !battle.cards.isEmpty { upgrades(battle) }
                }.frame(width: g.size.width, height: g.size.height)
            }
        }
        .onChange(of: dragging) { _, active in if !active { stopMoving() } }
        .onChange(of: runtime.battle?.paused) { _, _ in clearInput() }
        .onChange(of: runtime.battle?.cards.isEmpty) { _, _ in clearInput() }
        .onDisappear { clearInput() }
        .confirmationDialog("이번 출격을 끝낼까요?", isPresented: $retreat, titleVisibility: .visible) {
            Button("현재 성과로 귀환", role: .destructive) { runtime.withdraw() }
            Button("계속 머무르기", role: .cancel) {}
        } message: { Text("전투를 종료하고 지금까지의 성과를 정산합니다. 주운 금화는 그대로 가져가요.") }
    }

    private func status(_ b: HaesolBattle) -> some View {
        let remaining = Int(ceil(max(0,b.duration - b.elapsed)))
        let target = b.enemies.first { $0.kind == "boss" || $0.kind == "midboss" } ?? b.enemies.first { $0.kind == "elite" }
        return VStack(spacing: 3) {
            HStack(spacing: 7) {
                Text("Lv.\(b.battleLevel)").foregroundStyle(gold)
                ProgressView(value: Double(min(b.xp,b.nextXP)), total: Double(max(1,b.nextXP)))
                    .tint(gold).accessibilityLabel("전투 경험치")
            }.font(.caption.bold()).allowsHitTesting(false)
            ZStack(alignment: .top) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading,spacing: 5) {
                        HStack(spacing: 9) {
                            Label("\(b.kills)", systemImage:"scope")
                            Label("\(b.salvageCollected)", systemImage:"circle.hexagongrid.fill")
                                .foregroundStyle(gold).accessibilityIdentifier("haesol.salvage")
                            if b.stones > 0 { Label("\(b.stones)", systemImage:"sparkles") }
                        }.font(.caption.monospacedDigit().bold())
                        HStack(spacing: 4) {
                            ForEach(b.skills.keys.sorted(),id:\.self) { key in skillBadge(key,b) }
                        }
                        if let end = b.tactics?.curseEnd {
                            Text("저주 \(Int(ceil(end-b.elapsed)))초").foregroundStyle(.orange)
                        }
                    }.allowsHitTesting(false)
                    Spacer()
                    Text("\(Int(ceil(b.hp))) / \(Int(b.maxHP))").font(.caption.monospacedDigit())
                        .padding(.top,10).accessibilityLabel("체력 \(Int(ceil(b.hp)))").allowsHitTesting(false)
                    Button { runtime.pause() } label: {
                        Image(systemName:"pause.fill").frame(width:44,height:44).background(.black.opacity(0.6),in:Circle())
                    }.accessibilityLabel("일시정지").accessibilityIdentifier("haesol.pause")
                }
                VStack(spacing: 2) {
                    Text(String(format:"%02d:%02d",remaining/60,remaining%60))
                        .font(.title3.monospacedDigit().bold()).foregroundStyle(b.collapsing ? Color.orange : Color.white)
                    if let enemy = target {
                        let title = enemy.kind == "boss" ? "최종 보스" : enemy.kind == "midboss" ? "중간 보스" : "정예"
                        let barrier = enemy.kind == "boss" && b.bossBarrier > 0 ? " · 결계 \(b.bossBarrier)%" : ""
                        Text(title + " · " + (enemy.species?.name ?? "통솔자") + barrier).lineLimit(1)
                        ProgressView(value:max(0,enemy.hp),total:max(1,enemy.maxHP))
                            .tint(enemy.kind == "elite" ? Color.purple : Color.orange)
                    }
                    if b.stageID == 36 { Text("동료 통과 \(b.escortCount)/4") }
                    if let notice = b.announcement {
                        Text(notice).bold().foregroundStyle(gold).padding(5).background(.black.opacity(0.75),in:Capsule())
                    } else if b.collapsing { Text("게이트 붕괴 · 마지막 공세").foregroundStyle(.orange) }
                    else if let prize = b.recentPrize { Text(prize.title + " 획득").foregroundStyle(gold) }
                    else if b.elapsed < 4, let first = b.skills.keys.first {
                        Text("이번 출격 · " + HaesolBattle.skillName(first,hasFlame:b.hasFlame)).accessibilityIdentifier("haesol.starter")
                    } else if let radio = runtime.stage.fieldRadio(at:b.elapsed) {
                        Text(radio.speaker + "  " + radio.text).lineLimit(2)
                    } else if let formation = b.formationTitle { Text(formation) }
                }.font(.caption.bold()).frame(maxWidth:218).minimumScaleFactor(0.72).allowsHitTesting(false)
            }
        }.foregroundStyle(.white).shadow(color:.black,radius:2,y:1)
            .background(alignment:.top) {
                LinearGradient(colors:[.black.opacity(0.78),.clear],startPoint:.top,endPoint:.bottom)
                    .padding(.horizontal,-15).padding(.top,-7).allowsHitTesting(false)
            }
    }

    private func skillBadge(_ key: String, _ b: HaesolBattle) -> some View {
        let form = b.awakenings[key]
        let level = b.skills[key] ?? 0
        let id = form.map { "awaken." + $0 } ?? key
        let face = HaesolCardPresentation(.init(id:id,title:"",detail:""), in:b)
        let ready = level == b.skillCap && b.stones > 0 && HaesolBattle.awakeningGuide(hasFlame:b.hasFlame)
            .contains { $0.skill == key && b.passives[$0.passive] != nil }
        let tint: Color = form != nil ? .orange : level == b.skillCap ? gold : .cyan
        return Image(face.artwork).resizable().scaledToFill().frame(width:31,height:31)
            .clipShape(RoundedRectangle(cornerRadius:6))
            .overlay(RoundedRectangle(cornerRadius:6).stroke(tint,lineWidth:1.5))
            .overlay(alignment:.bottomTrailing) {
                Text(form != nil || ready ? "✦" : "\(level)").font(.caption2.bold())
                    .padding(.horizontal,3).background(.black.opacity(0.85),in:Capsule())
                    .foregroundStyle(tint)
            }.accessibilityLabel(face.name + " \(level)단계")
    }

    private var joystick: some View {
        GeometryReader { region in
            let diameter = min(144, max(112, region.size.height * 0.60))
            let travel = diameter * 0.31
            let origin = stickOrigin ?? .zero
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack {
                    Circle().fill(.black.opacity(0.36))
                        .overlay(Circle().strokeBorder(.white.opacity(0.39), lineWidth: 1.5))
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.title3).foregroundStyle(.white.opacity(0.36))
                    Circle().fill(.white.opacity(dragging ? 0.84 : 0.62))
                        .frame(width: diameter * 0.35, height: diameter * 0.35).offset(stick)
                }.frame(width: diameter, height: diameter)
                    .position(origin)
                    .opacity(stickOrigin == nil ? 0 : 1)
                    .allowsHitTesting(false)
            }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in
                        // 손가락이 반경을 넘으면 받침도 따라가서 즉시 반대 방향으로 틀 수 있다.
                        let base = stickOrigin ?? value.startLocation
                        let dx = value.location.x - base.x, dy = value.location.y - base.y
                        let length = hypot(dx, dy)
                        let excess = max(0, length - travel) / max(1, length)
                        stickOrigin = CGPoint(x: base.x + dx * excess, y: base.y + dy * excess)
                        let fraction = min(1, max(0, (length - 5) / (travel - 5)))
                        let scale = fraction / max(1, length)
                        stick = CGSize(width: dx * scale * travel, height: dy * scale * travel)
                        runtime.steering = CGVector(dx: dx * scale, dy: dy * scale)
                    }.onEnded { _ in stopMoving() })
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("이동 조이스틱").accessibilityHint("화면 왼쪽 어디서든 원하는 방향으로 끌어 이동")
            .accessibilityIdentifier("haesol.joystick")
    }

    private func stopMoving() {
        stickOrigin = nil
        stick = .zero
        runtime.steering = .zero
    }

    private func sun(_ b: HaesolBattle) -> some View {
        VStack(spacing: 3) {
            Image(systemName: "sun.max.fill").font(.title2)
            Text(cancellingSun ? "발동 취소" : targeting ? "놓아서 발동" : "해오름").font(.caption.bold())
        }.foregroundStyle(.black).frame(width: 70, height: 70)
            .background(cancellingSun ? Color.gray : gold, in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                updateSunAim(v, player: b.player)
            }.onEnded { v in
                updateSunAim(v, player: b.player)
                if !cancellingSun { runtime.ignite() }
                targeting = false; cancellingSun = false
            })
            .accessibilityLabel("해오름 발동").accessibilityHint("누르면 자동 조준, 끌면 방향 지정, 버튼으로 돌아오면 취소")
            .accessibilityAddTraits(.isButton).accessibilityAction { runtime.aiming = nil; runtime.ignite() }
    }

    private func updateSunAim(_ drag: DragGesture.Value, player: HaesolPoint) {
        let dx = drag.translation.width, dy = drag.translation.height
        if hypot(dx,dy) > 8 { targeting = true }
        cancellingSun = targeting && hypot(drag.location.x - 35, drag.location.y - 35) <= 35
        runtime.aiming = targeting && !cancellingSun
            ? HaesolPoint(x: player.x + Double(dx)*2.5, y: player.y + Double(dy)*2.5) : nil
    }

    private func clearInput() {
        stopMoving(); targeting = false; cancellingSun = false; runtime.aiming = nil
    }

    private var resultPending: Bool {
        guard let battle = runtime.battle else { return false }
        return battle.outcome != "playing"
    }

    private var pausePanel: some View {
        VStack(spacing: 8) {
            HStack {
                Text(resultPending ? "정산 대기" : "일시정지").font(.headline)
                if let b = runtime.battle {
                    Text("\(runtime.stage.title)  ·  \(Int(b.elapsed)/60)분 \(Int(b.elapsed)%60)초")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Button(resultPending ? "결과 저장 재시도" : runtime.battle?.cards.isEmpty == false ? "카드로 돌아가기" : "계속 싸우기") { runtime.resume() }
                    .buttonStyle(.borderedProminent).tint(.orange).accessibilityIdentifier("haesol.resume")
            }
            ScrollView {
                if let b = runtime.battle {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            stats(b).frame(minWidth: 170)
                            loadout(b, active: true).frame(minWidth: 190)
                            loadout(b, active: false).frame(minWidth: 151)
                        }
                        VStack(spacing: 10) { stats(b); loadout(b, active: true); loadout(b, active: false) }
                    }
                    if let report = b.runReport, report.total > 0 {
                        damageBreakdown(report)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
            HStack {
                if runtime.battle?.tactics?.auto == true {
                    Button("자동 성장 끄기") { runtime.autoGrowth(false) }
                }
                Button("외전 설정", action: settings)
                Button("저장하고 본편으로", action: exit).accessibilityIdentifier("haesol.saveExit")
                if !resultPending {
                    Button("이번 출격 종료") { retreat = true }.accessibilityIdentifier("haesol.retreat")
                }
            }.font(.subheadline).buttonStyle(.bordered)
        }.padding(.horizontal, 20).padding(.vertical, 10)
            .background(Color(red: 0.025, green: 0.04, blue: 0.065).opacity(0.96))
    }

    private func damageBreakdown(_ report: HaesolRunReport) -> some View {
        let total = report.total
        return VStack(alignment: .leading, spacing: 7) {
            Text("누적 피해 기여도").foregroundStyle(gold).bold()
            ForEach(report.ranking, id: \.self) { key in
                let damage = report.dealt[key] ?? 0
                HStack {
                    Text(key).frame(minWidth: 96, alignment: .leading)
                    ProgressView(value: damage, total: total).tint(gold)
                    Text("\(Int(damage)) · \(100 * damage / total, specifier: "%.1f")%")
                        .monospacedDigit().fixedSize()
                }
            }
        }.font(.caption).padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func stats(_ b: HaesolBattle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("전투 Lv.\(b.battleLevel)  ·  \(b.kills) 토벌").foregroundStyle(gold).bold()
                .accessibilityIdentifier("haesol.stats.level")
            Text("체력  \(Int(ceil(b.hp))) / \(Int(b.maxHP))")
            ProgressView(value: max(0, min(b.hp, b.maxHP)), total: b.maxHP).tint(.mint)
            Text("경험치  \(b.xp) / \(b.nextXP)")
            Text("피해 +\(b.strikeBonus, specifier: "%.1f")  ·  공속 +\(Int((b.attackSpeedBonus * 100).rounded()))%")
            Text("이속 \(Int(b.moveSpeed))  ·  피해 감소 \(Int((b.damageReduction * 100).rounded()))%")
            Text("각성석 \(b.stones)  ·  회수 수당 \(b.salvageCollected)")
            if b.shielded || b.overcharged || b.canRevive || b.moveSpeed > 154 {
                Text([b.shielded ? "결계" : "", b.overcharged ? "과충전" : "", b.canRevive ? "부활 가능" : "",
                      b.moveSpeed > 154 ? "질주" : ""].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.mint)
            }
        }.font(.caption.monospacedDigit()).frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("haesol.pause.stats")
    }

    private func loadout(_ b: HaesolBattle, active: Bool) -> some View {
        let entries = active ? b.skills : b.passives
        let cap = active ? b.skillCap : b.passiveCap
        return VStack(alignment: .leading, spacing: 9) {
            Text((active ? "액티브" : "패시브") + "  \(entries.count)/\(b.slotCount)")
                .bold().foregroundStyle(active ? gold : Color.mint)
                .accessibilityIdentifier(active ? "haesol.stats.active" : "haesol.stats.passive")
            if entries.isEmpty { Text("아직 획득한 기술이 없어요").foregroundStyle(.secondary) }
            ForEach(entries.keys.sorted(), id: \.self) { key in
                let form = b.awakenings[key]
                let name = active ? HaesolBattle.skillName(form ?? key, hasFlame: b.hasFlame) : HaesolBattle.passiveName(key)
                HStack(spacing: 4) {
                    Text(form == nil ? name : "✦ " + name).foregroundStyle(form == nil ? Color.white : gold)
                    Spacer(minLength: 3)
                    Text("Lv.\(entries[key] ?? 0)/\(cap)").monospacedDigit().bold()
                        .accessibilityIdentifier("haesol.stats.rank." + key)
                }
                if active, form == nil {
                    let paths = HaesolBattle.awakeningGuide(hasFlame:b.hasFlame).filter { $0.skill == key }
                    ForEach(paths.indices,id:\.self) { i in
                        let path = paths[i]
                        let owns = b.passives[path.passive] != nil
                        let blocked = !owns && b.passives.count == b.slotCount
                        Text(path.title + "  ·  " + (owns ? "✓ " : "○ ") + HaesolBattle.passiveName(path.passive)
                             + (blocked ? " · 빈칸 없음" : b.stones > 0 ? " · 각성석 ✓" : " · 각성석 필요"))
                            .font(.caption2).foregroundStyle(blocked ? .orange : Color.secondary)
                    }
                }
            }
        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func upgrades(_ b: HaesolBattle) -> some View {
        HaesolUpgradePanel(battle: b, runtime: runtime, pause: { runtime.pause() }, choose: { runtime.pick($0) })
    }
}

private struct HaesolUpgradePanel: View {
    let battle: HaesolBattle
    let runtime: HaesolRuntime
    let pause: () -> Void
    let choose: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geometry in
            let width = min(790, max(1, geometry.size.width - 28))
            let list = typeSize.isAccessibilitySize || width < 455
            let columns = list ? 1 : min(battle.cards.count, typeSize >= .xxxLarge ? 2 : 3)
            let grid = Array(repeating: GridItem(.flexible(), spacing: 11, alignment: .top), count: max(1, columns))
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text(battle.cards.first?.id.hasPrefix("curse.") == true ? "저주받은 상자" : battle.canAutoGrow ? "한계 돌파" : "전투 성장").font(.system(.title2, design: .serif).weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        if !typeSize.isAccessibilitySize {
                            Text("Lv.\(battle.battleLevel)").font(.caption.monospacedDigit().bold())
                                .foregroundStyle(.white.opacity(0.7)).accessibilityLabel("전투 레벨 \(battle.battleLevel)")
                        }
                        Spacer()
                        if battle.canAutoGrow {
                            Button("이후 자동 성장") { runtime.autoGrowth(true) }
                                .accessibilityHint("체력이 55% 미만이면 회복하고 그 외에는 위력을 높입니다. 각성은 직접 선택합니다.")
                        } else if battle.canReroll {
                            Button { runtime.rerollCards() } label: {
                                Label("다시 뽑기 \(battle.rerollsLeft)",systemImage:"arrow.clockwise")
                            }.accessibilityIdentifier("haesol.reroll")
                        }
                        Button(action: pause) {
                            ViewThatFits(in: .horizontal) {
                                Label("능력치·조합", systemImage: "list.bullet.rectangle").fixedSize()
                                Image(systemName: "list.bullet.rectangle")
                            }.font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
                        }.accessibilityLabel("능력치와 각성 조합 확인").accessibilityIdentifier("haesol.pause")
                    }
                    LazyVGrid(columns: grid, alignment: .leading, spacing: 11) {
                        ForEach(battle.cards) { card in
                            let face = HaesolCardPresentation(card, in: battle)
                            Button { choose(card.id) } label: {
                                HaesolUpgradeCard(face: face, horizontal: list && !typeSize.isAccessibilitySize)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel([face.kind.rawValue, face.name, face.level, face.detail, face.connection, face.delta, face.warning]
                                .compactMap { $0 }.joined(separator: ", "))
                            .accessibilityHint("선택하면 이번 출격에 적용합니다.")
                            .accessibilityIdentifier("haesol.card.\(card.id)")
                        }
                    }
                    .frame(maxWidth: !list && columns < 3 ? CGFloat(columns) * 248 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .frame(width: width)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background {
                LinearGradient(colors: [Color(red: 0.025, green: 0.04, blue: 0.075).opacity(0.91),
                                        .black.opacity(0.90)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
            .foregroundStyle(.white)
        }
    }
}

private struct HaesolUpgradeCard: View {
    let face: HaesolCardPresentation
    let horizontal: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var accent: Color {
        switch face.kind {
        case .newSkill: return Color(red: 0.49, green: 0.90, blue: 0.86)
        case .upgrade, .bolster: return Color(red: 0.95, green: 0.81, blue: 0.54)
        case .newPassive, .passiveUpgrade: return Color(red: 0.79, green: 0.72, blue: 0.98)
        case .awakening: return Color(red: 1.0, green: 0.71, blue: 0.33)
        case .heal: return Color(red: 0.56, green: 0.89, blue: 0.66)
        case .risk: return .orange
        case .skip, .hold: return Color(red: 0.74, green: 0.80, blue: 0.86)
        }
    }
    private var art: some View {
        Color.black.aspectRatio(2.15, contentMode: .fit)
            .overlay {
                Image(face.artwork).resizable().scaledToFill()
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, .black.opacity(0.60)], startPoint: .top, endPoint: .bottom)
                    }
            }
            .clipped()
            .accessibilityHidden(true)
    }
    private var text: some View {
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(face.name).font(.system(.headline, design: .serif).weight(.bold)).fixedSize()
                    Spacer(minLength: 0)
                    if let level = face.level { Text(level).font(.caption.monospacedDigit().bold()).foregroundStyle(accent).fixedSize() }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(face.name).font(.system(.headline, design: .serif).weight(.bold))
                    if let level = face.level { Text(level).font(.caption.monospacedDigit().bold()).foregroundStyle(accent) }
                }
            }
            if let delta = face.delta {
                Text(delta).font(.caption.monospacedDigit().bold()).foregroundStyle(.mint)
            }
            if face.delta == nil || face.kind == .newSkill || face.kind == .newPassive {
                Text(face.detail).font(.subheadline).foregroundStyle(.white.opacity(0.90))
            }
            if let warning = face.warning { Text(warning).font(.caption.bold()).foregroundStyle(.orange) }
            if let link = face.connection {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "link").font(.caption2).accessibilityHidden(true)
                    Text((face.isIngredient ? "각성 재료 · " : "") + link).font(.caption.bold())
                }.foregroundStyle(face.isIngredient ? Color.yellow : accent).padding(.top, 2)
            }
        }.fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
    }
    private var labeledArt: some View {
        art.overlay(alignment: .bottomLeading) {
            Text(face.kind.rawValue).font(.caption.weight(.bold)).foregroundStyle(accent)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color.black.opacity(0.82)).padding(6)
        }
    }
    var body: some View {
        Group {
            if horizontal {
                HStack(spacing: 0) { labeledArt.frame(width: 116); text }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if typeSize.isAccessibilitySize {
                        // 큰 글씨에서도 그림이 가로 화면 한 장을 전부 차지하지 않도록 제한한다.
                        art.frame(maxWidth: 235)
                        Text(face.kind.rawValue).font(.caption.bold()).foregroundStyle(accent).padding([.top, .leading], 10)
                    } else { labeledArt }
                    text
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.042, green: 0.063, blue: 0.087))
        .overlay { Rectangle().strokeBorder(face.isIngredient ? Color.yellow.opacity(0.85) : accent.opacity(face.kind == .awakening ? 0.90 : 0.44), lineWidth: face.isIngredient ? 2 : 1) }
        .overlay {
            if face.kind == .awakening { Rectangle().inset(by: 3).stroke(accent.opacity(0.52), lineWidth: 1) }
        }
        .overlay { HaesolMetalCorners().stroke(accent, lineWidth: 2).padding(1).allowsHitTesting(false) }
        .contentShape(Rectangle())
    }
}

private struct HaesolMetalCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let size: CGFloat = min(10, rect.width / 10, rect.height / 10)
        var path = Path()
        for (x, dx) in [(rect.minX, size), (rect.maxX, -size)] {
            for (y, dy) in [(rect.minY, size), (rect.maxY, -size)] {
                path.move(to: CGPoint(x: x + dx, y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + dy))
            }
        }
        return path
    }
}
