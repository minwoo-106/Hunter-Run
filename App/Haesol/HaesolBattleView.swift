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
    private let gold = Color(red: 1, green: 0.76, blue: 0.36)

    var body: some View {
        GeometryReader { g in
            if let battle = runtime.battle {
                ZStack {
                    HaesolArena(runtime: runtime, reduceMotion: reduced).allowsHitTesting(false)
                    if !battle.paused && battle.cards.isEmpty {
                        joystick
                            .frame(width: g.size.width * 0.5, height: g.size.height * 0.67)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        VStack {
                            status(battle)
                            Spacer()
                            HStack(alignment: .bottom) {
                                if battle.elapsed < 12 {
                                    Text(battle.elapsed < 6 ? "왼쪽 아래 어디든 눌러 끌면 이동해요" : "푸른 결정은 경험치, 금화는 훈련 수당이에요")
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
        let remaining = max(0, Int(ceil(b.duration - b.elapsed)))
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(runtime.stage.title).font(.caption.bold())
                ProgressView(value: max(0,min(b.hp,b.maxHP)), total: max(1,b.maxHP)).tint(.mint)
                    .accessibilityLabel("체력").accessibilityValue("\(Int(max(0,b.hp)))")
                ProgressView(value: Double(min(b.xp,b.nextXP)), total: Double(max(1,b.nextXP))).tint(gold)
                    .accessibilityLabel("전투 경험치")
                HStack(spacing: 6) {
                    Text("Lv.\(b.battleLevel) · 토벌 \(b.kills)")
                    if b.stones > 0 { Label("\(b.stones)", systemImage: "sparkles").accessibilityLabel("각성석 \(b.stones)") }
                    Label("\(b.salvageCollected)", systemImage: "circle.hexagongrid.fill")
                        .foregroundStyle(gold).accessibilityLabel("회수 수당 \(b.salvageCollected)")
                        .accessibilityIdentifier("haesol.salvage")
                }.font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.76)
            }.frame(width: 155, alignment: .leading).padding(8).background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 8))
            Spacer()
            if b.elapsed < 4, b.skills.count == 1, let first = b.skills.keys.first {
                Text("이번 출격 · " + HaesolBattle.skillName(first, hasFlame: b.hasFlame))
                    .font(.subheadline.bold()).foregroundStyle(gold).padding(8)
                    .background(.black.opacity(0.78), in: Capsule()).accessibilityIdentifier("haesol.starter")
                Spacer()
            } else if let radio = runtime.stage.fieldRadio(at: b.elapsed) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(radio.speaker).font(.caption2.bold()).foregroundStyle(gold)
                    Text(radio.text).font(.caption).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: 225, alignment: .leading).padding(7)
                    .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 8))
                Spacer()
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(format: "%02d:%02d", remaining/60, remaining%60)).font(.title3.monospacedDigit().bold())
                Text(b.stageID == 36 ? "동료 통과 \(b.escortCount)/4" : b.isFinalTargetDefeated ? "통로 유지" : remaining <= 110 ? "우선 표적 토벌" : b.formationTitle ?? "포위망 돌파")
                    .font(.caption2.bold()).foregroundStyle(gold)
            }.padding(7).background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 8))
            Button { runtime.pause() } label: { Image(systemName: "pause.fill").frame(width: 44, height: 44).background(.black.opacity(0.75), in: Circle()) }
                .accessibilityLabel("일시정지").accessibilityIdentifier("haesol.pause")
        }
    }

    private var joystick: some View {
        GeometryReader { region in
            let diameter = min(144, max(112, region.size.height * 0.60))
            let radius = diameter / 2
            let travel = diameter * 0.31
            let origin = stickOrigin ?? CGPoint(x: radius + 18, y: region.size.height - radius - 14)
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
                    .position(x: min(max(radius, origin.x), region.size.width - radius),
                              y: min(max(radius, origin.y), region.size.height - radius))
            }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in
                        stickOrigin = value.startLocation
                        let dx = value.translation.width, dy = value.translation.height
                        let length = hypot(dx, dy)
                        let fraction = min(1, max(0, (length - 5) / (travel - 5)))
                        let scale = fraction / max(1, length)
                        stick = CGSize(width: dx * scale * travel, height: dy * scale * travel)
                        runtime.steering = CGVector(dx: dx * scale, dy: dy * scale)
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
            Text(targeting ? "놓아서 발동" : "해오름").font(.caption.bold())
        }.foregroundStyle(.black).frame(width: 70, height: 70)
            .background(gold, in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let dx = v.translation.width, dy = v.translation.height
                targeting = hypot(dx,dy) > 8
                runtime.aiming = targeting ? HaesolPoint(x: b.player.x + Double(dx)*2.5, y: b.player.y + Double(dy)*2.5) : nil
            }.onEnded { _ in targeting = false; runtime.ignite() })
            .accessibilityLabel("해오름 발동").accessibilityHint("누르면 자동 조준, 끌면 방향 지정")
            .accessibilityAddTraits(.isButton).accessibilityAction { runtime.aiming = nil; runtime.ignite() }
    }

    private func clearInput() {
        stopMoving(); targeting = false; runtime.aiming = nil
    }

    private var pausePanel: some View {
        ZStack {
            Color.black.opacity(0.82)
            ScrollView {
                VStack(spacing: 12) {
                    Text("일시정지").font(.system(.title, design: .serif).bold())
                    if let b = runtime.battle {
                        Text("\(runtime.stage.title) · 경과 \(Int(b.elapsed)/60)분 \(Int(b.elapsed)%60)초 · 회수한 수당 \(b.salvageCollected)")
                            .font(.subheadline.monospacedDigit())
                        Text(b.skills.keys.sorted().map { HaesolBattle.skillName(b.awakenings[$0] ?? $0, hasFlame: b.hasFlame) }.joined(separator: "  ·  ")).font(.caption).foregroundStyle(gold)
                        Text("기술 피해 보너스 +\(b.strikeBonus, specifier: "%.1f") · 최대 체력 \(Int(b.maxHP))")
                            .font(.caption.monospacedDigit())
                        if !b.passives.isEmpty {
                            Text(b.passives.keys.sorted().map { HaesolBattle.passiveName($0) + " " + String(b.passives[$0] ?? 0) + "단계" }.joined(separator: " · "))
                                .font(.caption)
                        }
                    }
                    Button("계속 싸우기") { runtime.resume() }.buttonStyle(.borderedProminent).tint(.orange).accessibilityIdentifier("haesol.resume")
                    HStack {
                        Button("소리와 진동", action: settings)
                        Button("저장하고 본편으로", action: exit).accessibilityIdentifier("haesol.saveExit")
                        Button("이번 출격 종료") { retreat = true }.accessibilityIdentifier("haesol.retreat")
                    }.buttonStyle(.bordered)
                }.padding(16).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
    private func upgrades(_ b: HaesolBattle) -> some View {
        HaesolUpgradePanel(battle: b, pause: { runtime.pause() }, choose: { runtime.pick($0) })
    }
}

private struct HaesolUpgradePanel: View {
    let battle: HaesolBattle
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
                        Text("전투 성장").font(.system(.title2, design: .serif).weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        if !typeSize.isAccessibilitySize {
                            Text("Lv.\(battle.battleLevel)").font(.caption.monospacedDigit().bold())
                                .foregroundStyle(.white.opacity(0.7)).accessibilityLabel("전투 레벨 \(battle.battleLevel)")
                        }
                        Spacer()
                        Button(action: pause) {
                            Image(systemName: "pause.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel("일시정지").accessibilityIdentifier("haesol.pause")
                    }
                    LazyVGrid(columns: grid, alignment: .leading, spacing: 11) {
                        ForEach(battle.cards) { card in
                            let face = HaesolCardPresentation(card, in: battle)
                            Button { choose(card.id) } label: {
                                HaesolUpgradeCard(face: face, horizontal: list && !typeSize.isAccessibilitySize)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel([face.kind.rawValue, face.name, face.level, face.detail, face.connection]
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
        case .hold: return Color(red: 0.74, green: 0.80, blue: 0.86)
        }
    }
    private var art: some View {
        Color.black.aspectRatio(16 / 9, contentMode: .fit)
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
            Text(face.detail).font(.subheadline).foregroundStyle(.white.opacity(0.90))
            if let link = face.connection {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "link").font(.caption2).accessibilityHidden(true)
                    Text(link).font(.caption)
                }.foregroundStyle(accent).padding(.top, 2)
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
        .overlay { Rectangle().strokeBorder(accent.opacity(face.kind == .awakening ? 0.90 : 0.44), lineWidth: 1) }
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
