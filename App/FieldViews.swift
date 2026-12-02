import SwiftUI

struct HunterTabBar: View {
    @EnvironmentObject var model: AppModel
    let onSelect: (Int) -> Void
    var isTransitioning = false
    private let labels = ["홈", "헌터", "헌터 활동", "협회 관리", "도감"]
    private let icons = ["house", "person.crop.circle", "figure.run", "building.2", "book"]
    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(labels.indices, id: \.self) { index in
                Button { onSelect(index) } label: {
                    item(labels[index], icon: icons[index], activity: index == 2, selected: model.selectedTab == index)
                }
                    .accessibilityLabel(labels[index]).accessibilityIdentifier("nav.\(index)")
                    .accessibilityAddTraits((model.selectedTab == index) ? .isSelected : [])
            }
            Button {
                model.interfaceFeedback()
                var entry = Transaction()
                entry.disablesAnimations = true
                withTransaction(entry) { model.showHaesol = true }
            } label: {
                item("외전", icon: "sunrise.fill")
            }
            .disabled(model.growthLocked)
            .accessibilityLabel("외전").accessibilityHint("해솔 키우기를 엽니다")
            .accessibilityIdentifier("nav.5")
        }.padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
            .buttonStyle(.plain).disabled(isTransitioning)
            .background(Theme.ink.opacity(0.98))
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }

    private func item(_ title: String, icon: String, activity: Bool = false, selected: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: activity ? 27 : 21, weight: .semibold))
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).frame(height: activity ? 64 : 54)
        .foregroundStyle(activity ? Theme.ink : selected ? Theme.teal : Theme.muted)
        .background {
            if activity { RoundedRectangle(cornerRadius: 21).fill(Theme.teal.gradient).shadow(color: Theme.teal.opacity(0.2), radius: 8, y: 3) }
            else if selected { RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.07)) }
        }
        .contentShape(Rectangle())
        .offset(y: activity ? -4 : 0)
    }
}

struct GearArtwork: View {
    let item: EquipmentDefinition
    var size: CGFloat = 96
    var body: some View {
        Image("Gear-" + item.id).resizable().scaledToFit()
            .frame(width: size, height: size)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 16))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(item.cores > 0 ? Color.orange.opacity(0.5) : Theme.teal.opacity(0.2)))
            .accessibilityLabel(item.name + " 장비 이미지")
    }
}

struct LoadoutStrip: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("현재 착용 장비").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(EquipmentSlot.playableCases, id: \.rawValue) { slot in
                    let id = model.save.profile.growth.equipped[slot.rawValue]
                    let item = model.progressionCatalog?.equipment.first { $0.id == id }
                    VStack(spacing: 8) {
                        if let item { GearArtwork(item: item, size: 64) }
                        else { Image(systemName: slot.symbol).font(.title).foregroundStyle(Theme.muted).frame(height: 64) }
                        Text(item?.name ?? slot.title + " 미착용").font(.caption).lineLimit(2)
                    }.frame(maxWidth: .infinity).padding(8).background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }
}

struct EquipmentDetailView: View {
    @EnvironmentObject var model: AppModel
    let item: EquipmentDefinition
    private var equipped: EquipmentDefinition? {
        let id = model.save.profile.growth.equipped[item.slot.rawValue]
        return model.progressionCatalog?.equipment.first { $0.id == id }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GearArtwork(item: item, size: 240).frame(maxWidth: .infinity)
                eyebrow("EQUIPMENT STAGE \(item.tier ?? 1)")
                Text(item.name).font(.largeTitle.bold())
                Text(item.slot.title + " · " + item.stageName).foregroundStyle(Theme.teal)
                Text(item.detail).font(.headline)
                EquipmentComparisonCard(item: item)
                Button(model.save.profile.equipmentJournal?.targetID == item.id ? "목표 지정 해제" : "다음 목표 장비로 지정") {
                    model.setEquipmentTarget(model.save.profile.equipmentJournal?.targetID == item.id ? nil : item.id)
                }.buttonStyle(GameButtonStyle()).disabled(model.growthLocked || model.save.profile.growth.owned.contains(item.id))
                    .accessibilityIdentifier("gear.target.toggle")
                EquipmentMemoryView(item: item)
                Text("장착한 장비의 효과는 다음 활동에 적용됩니다. 활동 중에는 장비를 바꿀 수 없습니다.").foregroundStyle(Theme.muted)
                Text("필요 자원 · 마정석 \(item.crystals) / 조사 \(item.research) / 코어 \(item.cores)").font(.callout)
                Text("장비지원부 Lv.\(item.supportLevel)").font(.caption).foregroundStyle(Theme.muted)
                if let hint = item.discoveryHint {
                    let achieved = (item.requiredDefeat.map { FieldDiscovery.defeated($0, in: model.save.profile) } ?? true)
                        && (item.requiredEvent.map { FieldDiscovery.events(in: model.save.profile).contains($0) } ?? true)
                    Label(hint, systemImage: achieved ? "checkmark.circle" : "lock.fill").font(.caption).foregroundStyle(Theme.teal)
                }
                ResourceStrip()
                if model.save.profile.growth.owned.contains(item.id) {
                    Button(model.save.profile.growth.equipped[item.slot.rawValue] == item.id ? "장착 해제" : "장착") { model.equip(item.id) }
                        .buttonStyle(GameButtonStyle(primary: true)).disabled(model.growthLocked)
                } else {
                    Button("장비 확보") { model.buy(item.id) }.buttonStyle(GameButtonStyle(primary: true))
                        .disabled(model.growthLocked || !item.available(to: model.save.profile) || model.save.profile.crystals < item.crystals || model.save.profile.research < item.research || model.save.profile.growth.cores < item.cores)
                }
            }.padding(22)
        }.labyrinthScreen().navigationTitle("장비 상세").navigationBarTitleDisplayMode(.inline)
    }
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @State private var filter: RunMode?
    private var runs: [RunSummary] { model.save.profile.runs.filter { filter == nil || ($0.mode ?? .contract) == filter } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                eyebrow("ACTIVITY JOURNAL")
                NavigationLink { ActivityReportView() } label: { Label("운동·성장 리포트", systemImage: "chart.bar.xaxis").font(.headline).frame(maxWidth: .infinity, alignment: .leading).card() }
                HStack {
                    metric("야외 거리", String(format: "%.1f km", runs.filter { !$0.activityEnvironment.isIndoor }.reduce(0) { $0 + $1.distance } / 1000)); Spacer()
                    metric("활동 횟수", "\(runs.count)회")
                }.card()
                Picker("활동 모드", selection: $filter) {
                    Text("전체").tag(nil as RunMode?)
                    ForEach(RunMode.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0)) }
                }.pickerStyle(.menu)
                if runs.isEmpty { ContentUnavailableView("아직 활동 기록이 없습니다", systemImage: "figure.walk", description: Text("실제 활동을 마치면 거리와 사건, 보상이 여기에 남습니다.")) }
                ForEach(runs) { run in
                    NavigationLink { RunDetailView(run: run) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { Text(run.date, style: .date); Spacer(); Image(systemName: "chevron.right") }
                            Text(run.mode?.title ?? "현장 사냥").font(.caption).foregroundStyle(Theme.teal)
                            Text(run.activityMeasure + " · " + clock(run.seconds)).font(.title3.bold())
                            Text(run.completedGoal ? "목표 완료" : "성과 저장").font(.caption).foregroundStyle(Theme.muted)
                        }.card()
                    }.buttonStyle(.plain)
                }
            }.padding(20)
        }.labyrinthScreen().navigationTitle("활동 기록").navigationBarTitleDisplayMode(.inline)
    }
}

struct RunDetailView: View {
    let run: RunSummary
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                eyebrow("MISSION REPORT")
                Text(run.mode?.title ?? "현장 사냥").font(.largeTitle.bold())
                Text(run.date, format: .dateTime.year().month().day().hour().minute()).foregroundStyle(Theme.muted)
                Text(run.activityEnvironment.title).font(.caption).foregroundStyle(Theme.teal)
                if let completion = run.completion { Label(completion.title, systemImage: "checkmark.seal.fill").foregroundStyle(Theme.teal) }
                HStack { metric(run.activityEnvironment.isIndoor ? "실내 걸음 수" : "거리", run.activityEnvironment.isIndoor ? "\(run.steps ?? 0)" : String(format: "%.2f km", run.distance / 1000)); Spacer(); metric(run.activityEnvironment.isIndoor ? "활동시간" : run.elapsedSeconds == nil ? "움직인 시간" : "경과시간", clock(run.activityEnvironment.isIndoor ? run.seconds : (run.elapsedSeconds ?? run.seconds))) }.card()
                if !run.activityEnvironment.isIndoor {
                    HStack {
                        if run.elapsedSeconds != nil { metric("움직인 시간", clock(run.seconds)); Spacer() }
                        metric(run.elapsedSeconds == nil ? "이동 평균 페이스" : "전체 평균 페이스", averagePace(seconds: run.elapsedSeconds ?? run.seconds, distance: run.distance))
                    }.card()
                    if run.elapsedSeconds == nil { Text("이전 기록에는 경과시간이 없어 움직인 시간으로 평균을 계산했어요.").font(.caption).foregroundStyle(Theme.muted) }
                }
                HStack { metric("목표", run.goal?.label ?? "시간 목표"); Spacer(); metric("결과", run.completedGoal ? "완료" : "성과 저장") }
                if !run.activityEnvironment.isIndoor, let seconds = run.runningSeconds { Text("달리기 \(clock(seconds)) · 걷기 \(clock(max(0, run.seconds - seconds)))").foregroundStyle(Theme.muted) }
                RewardReceiptView(run: run)
                if run.rewardPercent == 50 { Text("실내 활동 보상 50% 적용").font(.caption).foregroundStyle(Theme.muted) }
                if let boss = run.majorBoss { BossReportView(report: boss) }
                if let report = run.paceReport { PaceFeedbackView(report: report) }
                else { Text(run.activityEnvironment.isIndoor ? "실내 기록은 야외 페이스 학습에 반영하지 않아요." : "이전 버전의 기록에는 페이스 관측 보고가 없습니다.").font(.caption).foregroundStyle(Theme.muted) }
                Text("현장 사건").font(.title2.bold())
                RunInsightCard(run: run)
                ActivityGrowthCard(run: run)
                if run.records.isEmpty { Text("기록된 사건이 없습니다. 이동 기록과 확보한 보상은 저장됐습니다.").foregroundStyle(Theme.muted) }
                ForEach(run.records) { record in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(record.title).font(.headline); Spacer(); Text(outcomeName(record.outcome)).font(.caption).foregroundStyle(Theme.teal) }
                        if record.damage > 0 { Text("게임 피해 \(Int(record.damage))" + (record.defeated == true ? " · 토벌 완료" : "")).font(.caption).foregroundStyle(Theme.muted) }
                    }.card()
                }
            }.padding(22)
        }.labyrinthScreen().navigationTitle("활동 상세").navigationBarTitleDisplayMode(.inline)
    }
}

struct FieldGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                eyebrow("FIELD MANUAL")
                guide("01 · 나에게 맞는 활동", "탐험은 걷기 중심의 조사, 계약은 페이스 유지와 선택적 추격, 게이트는 해금 후 입장하는 고위험 의뢰입니다.")
                guide("실내 훈련 게이트", "활동 장소에서 실내 러닝을 선택하면 제자리 달리기와 러닝머신 모두 이용할 수 있어요. 아이폰을 손에 들거나 몸에 지니고 움직임 확인 후 입장해요. GPS·워치 없이 움직인 시간으로 전투하며, 거리·페이스는 기록하지 않아요. 실내 시간도 의뢰와 승급 자격에 포함돼요. 화면을 잠그거나 다른 앱으로 이동하면 일시정지해요.")
                guide("02 · 목표와 종료", "시간·거리 목표는 달성하면 자동 종료합니다. 자유 활동은 직접 종료합니다. 일찍 마쳐도 확보한 성과를 저장하며, 모의 활동은 실제 보상을 지급하지 않습니다.")
                guide("03 · 멈춰도 괜찮습니다", "신호 대기처럼 잠깐 멈춘 동안에는 판정도 멈춥니다. 직접 일시정지했다면 ‘계속’을 눌러 재개하세요. 화면을 보지 않아도 음성으로 사건을 안내합니다.")
                guide("04 · 보상에서 성장으로", "헌터의 장비 보관함에서 장비를 확보하고 장착하세요. 하단 오른쪽 협회 관리에서 부서를 확장하면 새로운 기능이 열립니다. 등급은 헌터의 협회 평가에서 심사합니다.")
                guide("05 · 게이트와 승급", "D급은 Lv.2·누적 활동 60분·기초 조사와 전용 심사 토벌이 필요해요. 관측부 Lv.2도 갖추면 일반 게이트가 열려요. 자유 활동 시간도 심사 자격에 포함되며, 다음 등급의 정확한 조건은 협회 평가에서 확인할 수 있어요.")
                guide("실내 러닝 보상과 일일 한도", "모든 실내 활동 경험치·마정석·조사 데이터가 50%예요. 각각 합산한 뒤 소수점은 버려요. 여러 번 나눠 해도 하루 합산 60분까지이며, 자유 모드도 남은 시간에 자동 종료돼요. 한국 시간 자정에 한도가 초기화되고 진행 중인 활동은 저장 후 종료해요. 정지·일시정지는 시간을 소모하지 않아요. 의뢰 완료 보상·핵심 재료·성장 조건은 유지하며, 야외는 보상 100%와 기존 자유 활동 시간을 유지해요.")
                guide("06 · 기록과 복구", "앱이 중단되면 홈에서 활동을 복구할 수 있습니다. 홈 상단 설정에서 저장 파일을 백업하고, 헌터에서 지난 활동의 사건과 보상을 확인하세요.")
            }.padding(22)
        }.labyrinthScreen().navigationTitle("활동과 성장 가이드").navigationBarTitleDisplayMode(.inline)
    }
    private func guide(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(title).font(.headline); Text(body).foregroundStyle(Theme.muted) }.card()
    }
}
