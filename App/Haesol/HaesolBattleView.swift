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
                            .frame(width: min(268, g.size.width * 0.40), height: min(240, g.size.height * 0.70))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        VStack {
                            status(battle)
                            Spacer()
                            HStack(alignment: .bottom) {
                                if battle.elapsed < 12 {
                                    Text(battle.elapsed < 6 ? "왼쪽 아래를 누르고 끌어 이동하세요" : "푸른 결정은 경험치, 금화는 훈련 수당이에요")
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
            let pad = HaesolThumbPad(size: region.size)
            let diameter = pad.diameter
            ZStack(alignment: .topLeading) {
                Color.clear
                ZStack {
                    Circle().fill(.black.opacity(0.36))
                        .overlay(Circle().strokeBorder(.white.opacity(0.39), lineWidth: 1.5))
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.title3).foregroundStyle(.white.opacity(0.36))
                    Circle().fill(.white.opacity(dragging ? 0.84 : 0.62))
                        .frame(width: diameter * 0.39, height: diameter * 0.39).offset(stick)
                }.frame(width: diameter, height: diameter)
                    .position(pad.center(for: stickOrigin))
                    .opacity(stickOrigin == nil ? 0.64 : 1)
                    .allowsHitTesting(false)
            }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in
                        let input = pad.track(from: stickOrigin ?? value.startLocation, to: value.location)
                        stickOrigin = input.reference
                        stick = input.knob
                        runtime.steering = CGVector(dx: input.axis.x, dy: input.axis.y)
                    }.onEnded { _ in stopMoving() })
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("이동 조이스틱").accessibilityHint("왼쪽 아래에서 원하는 방향으로 끌어 이동")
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
    private enum Selection: Equatable {
        case card(String), automatic
    }

    let battle: HaesolBattle
    let runtime: HaesolRuntime
    let pause: () -> Void
    let choose: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection: Selection?

    private var confirmable: Bool {
        switch selection {
        case .card(let id): return battle.cards.contains { $0.id == id }
        case .automatic: return battle.canAutoGrow
        case nil: return false
        }
    }

    private func confirm() {
        guard confirmable, let pending = selection else { return }
        selection = nil
        switch pending {
        case .card(let id): choose(id)
        case .automatic: runtime.autoGrowth(true)
        }
    }

    private var heading: String {
        if battle.cards.first?.id.hasPrefix("curse.") == true { return "저주받은 상자" }
        return battle.canAutoGrow ? "한계 돌파" : "전투 성장"
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(heading).font(.system(.title2, design: .serif).bold()).accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize {
                Text("Lv.\(battle.battleLevel)").font(.caption.monospacedDigit().bold())
                    .foregroundStyle(.white.opacity(0.85)).accessibilityLabel("전투 레벨 \(battle.battleLevel)")
            }
            Spacer(minLength: 3)
            if battle.canAutoGrow {
                Button {
                    selection = .automatic
                } label: {
                    toolLabel("이후 자동 성장", icon: selection == .automatic ? "checkmark.circle.fill" : "forward.end")
                }
                .accessibilityAddTraits(selection == .automatic ? .isSelected : [])
                .accessibilityHint("확인을 누르면 이후 체력이 55% 미만일 때 회복하고 그 외에는 위력을 높입니다. 각성은 직접 선택합니다.")
            } else if battle.canReroll {
                Button {
                    selection = nil
                    runtime.rerollCards()
                } label: {
                    toolLabel("다시 뽑기 \(battle.rerollsLeft)", icon: "arrow.clockwise")
                }.accessibilityIdentifier("haesol.reroll")
            }
            Button(action: pause) {
                toolLabel("능력치·조합", icon: "list.bullet.rectangle")
            }.accessibilityLabel("능력치와 각성 조합 확인").accessibilityIdentifier("haesol.pause")
        }
        .shadow(color: .black, radius: 2)
    }

    private func toolLabel(_ title: String, icon: String) -> some View {
        ViewThatFits(in: .horizontal) {
            Label(title, systemImage: icon).fixedSize()
            Image(systemName: icon).accessibilityLabel(title)
        }
        .font(.subheadline.bold())
        .frame(minWidth: 44, minHeight: 44)
    }

    private var confirmButton: some View {
        Button(action: confirm) {
            Label("확인", systemImage: "checkmark")
                .font(.headline.bold())
                .frame(minWidth: 112, minHeight: 44)
                .foregroundStyle(confirmable ? Color.black : .white.opacity(0.72))
                .background(confirmable ? Color(red: 1, green: 0.79, blue: 0.44) : Color(white: 0.16), in: Capsule())
                .overlay { Capsule().strokeBorder(.white.opacity(confirmable ? 0.65 : 0.22)) }
        }
        .buttonStyle(.plain)
        .disabled(!confirmable)
        .accessibilityHint("고른 강화를 적용하고 전투를 계속합니다.")
        .accessibilityIdentifier("haesol.growth.confirm")
    }

    private func cardButton(_ card: HaesolCard) -> some View {
        let face = HaesolCardPresentation(card, in: battle)
        let selected = selection == .card(card.id)
        return Button { selection = .card(card.id) } label: {
            HaesolUpgradeCard(face: face, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([face.kind.rawValue, face.name, face.level, face.detail, face.connection, face.delta, face.warning]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("카드를 고른 뒤 아래 확인을 눌러 적용하세요.")
        .accessibilityIdentifier("haesol.card.\(card.id)")
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, min(688, geometry.size.width - 32))
            let singleColumn = typeSize.isAccessibilitySize || width < 430
            let limit = singleColumn ? 1 : (typeSize >= .xxxLarge ? 2 : 3)
            let count = max(1, min(limit, battle.cards.count))
            let deckWidth = min(width, CGFloat(count) * (singleColumn ? 350 : 205) + CGFloat(count - 1) * 10)
            let cardWidth = (deckWidth - CGFloat(count - 1) * 10) / CGFloat(count)
            VStack(spacing: 5) {
                header
                GeometryReader { space in
                    ScrollView {
                        Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
                            ForEach(Array(stride(from: 0, to: battle.cards.count, by: count)), id: \.self) { start in
                                GridRow {
                                    ForEach(battle.cards[start..<min(start + count, battle.cards.count)]) { card in
                                        cardButton(card).frame(width: cardWidth)
                                    }
                                }
                            }
                        }
                        .frame(width: deckWidth)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: space.size.height)
                    }.scrollBounceBehavior(.basedOnSize)
                }
                confirmButton
            }
            .padding(.vertical, 7)
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.37).ignoresSafeArea())
            .foregroundStyle(.white)
            .onChange(of: battle.cards.map(\.id)) { _, _ in selection = nil }
        }
    }
}

private struct HaesolUpgradeCard: View {
    let face: HaesolCardPresentation
    let selected: Bool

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
        Color(red: 0.035, green: 0.044, blue: 0.064).aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                Image(face.artwork).resizable().scaledToFit()
            }
            .clipped()
            .accessibilityHidden(true)
    }
    private var text: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(face.kind.rawValue).font(.caption2.bold()).foregroundStyle(accent)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            art
            Rectangle().fill(accent.opacity(0.6)).frame(height: 1)
            text
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.042, green: 0.063, blue: 0.087))
        .overlay { Rectangle().strokeBorder(face.isIngredient ? Color.yellow.opacity(0.85) : accent.opacity(face.kind == .awakening ? 0.90 : 0.44), lineWidth: face.isIngredient ? 2 : 1) }
        .overlay {
            if face.kind == .awakening { Rectangle().inset(by: 3).stroke(accent.opacity(0.52), lineWidth: 1) }
        }
        .overlay { HaesolMetalCorners().stroke(accent, lineWidth: 2).padding(1).allowsHitTesting(false) }
        .overlay {
            if selected { Rectangle().strokeBorder(.white, lineWidth: 3) }
        }
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette).foregroundStyle(.black, .white)
                    .padding(6).accessibilityHidden(true)
            }
        }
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
