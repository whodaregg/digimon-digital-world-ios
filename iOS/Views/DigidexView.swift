import SwiftUI
import DigitalWorldCore

struct SpriteThumbnail: View {
    @Environment(\.gameLanguage) private var uiLanguage
    private func l(_ source: String) -> String { GameLocalization.text(source,language: uiLanguage) }

    private static let manifest = try? SpriteLibrary.manifest()
    let id: String
    var size: CGFloat = 48
    var silhouette = false
    var body: some View {
        Group {
            if let definition = Self.manifest?.sprites[id],
               let data = try? SpriteLibrary.imageData(id: id), let image = UIImage(data: data) {
                Image(uiImage: image).resizable().interpolation(.none)
                    .frame(width: size*CGFloat(definition.columns),height: size*CGFloat(definition.rows))
                    .frame(width: size,height: size,alignment: .topLeading).clipped()
                    .brightness(silhouette ? -1 : 0)
            } else {
                Image(systemName: "questionmark.square.dashed").frame(width: size,height: size)
                    .accessibilityLabel(l("像素素材缺失"))
            }
        }.accessibilityHidden(true)
    }
}

struct DigidexView: View {
    @Environment(\.gameLanguage) private var uiLanguage
    private func l(_ source: String) -> String { GameLocalization.text(source,language: uiLanguage) }

    @ObservedObject var model: WorldViewModel
    @State private var query = ""
    @State private var attribute = "all"
    @State private var stage = "all"
    @State private var selected: Species?
    @State private var deviceFilter = "all"
    @State private var collectionFilter = "all"
    private var filteredSpecies: [Species] {
        guard let database = model.database else { return [] }
        return database.species.filter { species in
            (query.isEmpty || [species.name,species.nameSC,species.nameTC,species.nameJP,species.id].contains { $0.localizedCaseInsensitiveContains(query) }) &&
            (attribute == "all" || Attribute(rawValue: attribute).map { species.matchesAttribute($0) } == true) && (stage == "all" || species.stage.rawValue == stage) &&
            (deviceFilter == "all" || species.devices.contains(deviceFilter)) &&
            (collectionFilter == "all" || discovery(species.id) != nil && (collectionFilter != "raised" || discovery(species.id) == .raised))
        }
    }

    var body: some View {
        Group {
        if let database = model.database {
            Panel(title: "DIGIDEX / \(model.state?.dex.count ?? 0) OF \(database.species.count)") {
                let raised = model.isSandbox ? model.state?.dex.values.filter { $0 == .raised }.count ?? 0 : model.collectionEntries.filter { $0.discovery == .raised }.count
                Readout(name: "已养成完成度",value: "\(raised * 100 / max(1,database.species.count))%")
                TextField(l("搜索名称 / ID"),text: $query).textFieldStyle(.roundedBorder)
                HStack {
                    Picker(l("属性"),selection: $attribute) {
                        Text(l("全部属性")).tag("all")
                        ForEach(Attribute.allCases,id: \.self) { value in Text(l(value.rawValue)).tag(value.rawValue) }
                    }
                    Picker(l("阶段"),selection: $stage) {
                        Text(l("全部阶段")).tag("all")
                        ForEach(Stage.allCases.filter { $0 != .unclassified },id: \.self) { value in Text(l(value.title)).tag(value.rawValue) }
                    }
                }.pickerStyle(.menu)
                HStack {
                    Picker(l(model.text(.device)),selection: $deviceFilter) {
                        Text(l(model.text(.all))).tag("all")
                        ForEach(database.devices.filter { $0.enabled }) { Text(l($0.name)).tag($0.id) }
                    }
                    Picker(l(model.text(.collection)),selection: $collectionFilter) {
                        Text(l(model.text(.all))).tag("all"); Text(l("已发现")).tag("discovered"); Text(l("已养成")).tag("raised")
                    }
                }.pickerStyle(.menu)
                if model.isSandbox { Text(l("SANDBOX图鉴 · 不计入正式收藏")).font(.caption).foregroundStyle(Palette.amber) }
                let filtered = filteredSpecies
                if filtered.isEmpty { Text(l("没有匹配角色，请调整筛选条件。")).font(.footnote).foregroundStyle(Palette.muted) }
                LazyVStack {
                    ForEach(filtered) { species in
                        let discovery = discovery(species.id)
                        let hidden = discovery == nil && model.isClassic && !species.devices.contains(ArchiveCareEngine.deviceID)
                        Button { selected = species } label: {
                            HStack(spacing: 14) {
                                SpriteThumbnail(id: species.id,size: 56,silhouette: hidden)
                                    .background(Palette.muted.opacity(0.15),in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading,spacing: 4) {
                                    Text(l(hidden ? "???" : species.localizedName(model.language))).font(.headline)
                                    if !model.isClassic && model.language != .english { Text(l(species.name)).font(.caption2) }
                                    Text(l(discovery == nil ? "未发现" : discovery == .raised ? "已养成" : "已遭遇"))
                                        .font(.system(.caption2,design: .monospaced)).foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                Text(l(species.stage.title)).font(.system(size: 8,design: .monospaced)).foregroundStyle(Palette.amber)
                                Image(systemName: "chevron.right").font(.caption2)
                            }.padding(.vertical,4).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            if model.isOriginal && !model.isClassic, let rules = database.colorRules(for: model.state?.deviceID ?? "dmc-ver1") {
                Panel(title: "EVOLUTION / COLOR Ver.1") {
                    Text(l("养成由照顾失误、训练、满腹、睡眠打扰和战绩决定；不使用经验升级。"))
                        .font(.footnote).foregroundStyle(Palette.muted)
                    ForEach(rules.evolutions) { route in
                        VStack(alignment: .leading,spacing: 4) {
                            Text(l("\(database.species.first { $0.id == route.from }?.nameSC ?? route.from) → \(database.species.first { $0.id == route.target }?.nameSC ?? route.target)"))
                                .font(.caption.bold())
                            Text(l(route.summary)).font(.caption2).foregroundStyle(Palette.muted)
                        }
                    }
                    Text(l("高阶进化依通算胜率判定：40%起25%、60%起50%、80%起必定。60～69%区间资料存在分歧，待实体机复核。"))
                        .font(.caption2).foregroundStyle(Palette.amber)
                    Text(l("电光暴龙兽与Ver.2偃月加鲁鲁兽通信对战后，无论胜败均可联展为Alter-S；不消耗本机备份伙伴。"))
                        .font(.caption2).foregroundStyle(Palette.muted)
                }
            } else if model.state?.deviceID == "ultimate-lab" {
            Panel(title: "EVOLUTION / 旧版实验分支") {
                Text(l("双指缩放、上下左右拖动。以下为本游戏养成路线，并非实体机官方条件。"))
                    .font(.caption).foregroundStyle(Palette.muted)
                EvolutionTreeView(species: database.species.filter { $0.devices.contains("ultimate-lab") })
            }
            }
            Text("共收录 \(model.database?.species.count ?? 0) 条角色记录。图鉴详情可开始养成，开发测试可选择全部角色。")
                .font(.caption2).foregroundStyle(Palette.muted)
        }
        }.sheet(item: $selected) { species in
            NavigationStack {
                detail(species)
                    .navigationTitle(l(species.name)).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(l("完成")) { selected = nil } } }
            }
        }
    }

    private func detail(_ species: Species) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if discovery(species.id) == nil && model.isClassic && !species.devices.contains(ArchiveCareEngine.deviceID) {
                    Panel(title: "???") { SpriteThumbnail(id: species.spriteID,size: 120,silhouette: true); Text(l(model.text(.unknown))) }
                } else {
                Panel(title: species.name.uppercased()) {
                    if discovery(species.id) != nil || !model.isClassic || species.devices.contains(ArchiveCareEngine.deviceID) { SpeciesPreview(id: species.spriteID,mode: model.display) }
                    else { SpriteThumbnail(id: species.id,size: 120,silhouette: true) }
                    Text(l("\(species.nameSC) / \(species.nameTC) / \(species.nameJP)")).font(.subheadline)
                    Readout(name: "阶段",value: species.stage.title)
                    Readout(name: "种族",value: species.type)
                    Readout(name: "属性",value: attributeText(species))
                    Readout(name: "必杀技",value: species.specialMove)
                    if !model.isOriginal || species.devices.contains(ArchiveCareEngine.deviceID) { Readout(name: "HP / 攻击 / 防御",value: "\(species.stats.hp) / \(species.stats.attack) / \(species.stats.defense)") }
                    if let entry = model.collectionEntries.first(where: { $0.id == species.id }) {
                        Readout(name: model.text(.obtainedCount),value: "\(entry.obtainedCount)")
                        Readout(name: model.text(.firstObtained),value: entry.firstObtained?.formatted(date: .abbreviated,time: .shortened) ?? "旧档未记录")
                    }
                    Readout(name: "首次登场",value: species.firstAppearance ?? "待核验")
                    Text(l(model.isOriginal && !species.devices.contains(ArchiveCareEngine.deviceID) ? "COLOR战斗使用力量与三次命中判定。睡眠和隐藏进化条件依公开资料实现，尚待实体机复核。" : "此页通用养成的成长条件与战斗数值为游戏平衡参数。"))
                        .font(.caption).foregroundStyle(Palette.amber)
                    if species.devices.contains(ArchiveCareEngine.deviceID) {
                        Text("阶段和进化目标引用角色资料，成长条件与战斗数值使用本游戏养成规则。")
                            .font(.caption).foregroundStyle(Palette.muted)
                        GameButton(title: "使用这只数码兽开始养成") {
                            if model.adoptArchive(species.id) { selected = nil }
                        }.accessibilityIdentifier("digidexAdopt")
                    }
                    if let reference = species.reference { referencePanel(reference) }
                    else if let source = species.referenceURL, let url = URL(string: source) { Link("角色资料来源",destination: url) }
                }
                if model.isOriginal && !model.isClassic && !species.devices.contains(ArchiveCareEngine.deviceID), let rules = model.database?.colorRules(for: model.state?.deviceID ?? "dmc-ver1") {
                    Panel(title: "Ver.1 / 条件") {
                        if let stats = rules.roster[species.id] {
                            Readout(name: "最低体重",value: "\(stats.minimumWeight) g")
                            Readout(name: "就寝 / 起床",value: stats.sleepHour.map { "\($0):00 / 08:00" } ?? "幼年期Ⅰ不睡眠")
                            Readout(name: "最大DP",value: "\(stats.maxDP)")
                        }
                        ForEach(rules.evolutions.filter { $0.from == species.id }) { route in
                            Text(l("→ \(route.target) · \(route.summary)")).font(.caption)
                        }
                        if species.id == "omegamon-alter-s" { Text(l("需要跨版本通信联展，目前仅作为Quest最终敌人。")) }
                    }
                } else if !species.evolutions.isEmpty {
                    Panel(title: "BRANCHES / 条件") {
                        ForEach(species.evolutions) { rule in
                            VStack(alignment: .leading,spacing: 6) {
                                let target = model.database?.species.first { $0.id == rule.target }
                                Text(l("→ \(target?.localizedName(model.language) ?? rule.target)")).font(.headline).foregroundStyle(Palette.mint)
                                Text(l("阶段成长 ≥\(rule.stageMinutes) 分钟 · 训练 ≥\(rule.minimumTraining) · 战斗 ≥\(rule.minimumBattles)"))
                                Text(l("胜率 ≥\(Int(rule.minimumWinRate*100))% · 失误 \(rule.minimumMistakes)…\(rule.maximumMistakes.map(String.init) ?? "不限")"))
                                Text(l("健康 ≥\(rule.minimumHealth) · 体重 \(rule.minimumWeight)…\(rule.maximumWeight)g · 亲密 ≥\(rule.minimumBond)"))
                                if let item = rule.requiredItem { Text(l("需要道具：\(item)")) }
                                Text(l("优先级 \(rule.priority)，健康且无伤病时检查"))
                            }.font(.caption).foregroundStyle(Palette.muted).padding(.vertical,5)
                        }
                    }
                }
                }
            }.pageStyle()
        }.background(Palette.background)
    }
    private func discovery(_ id: String) -> Discovery? {
        model.isSandbox ? model.state?.dex[id] : model.collectionEntries.first(where: { $0.id == id })?.discovery ?? model.state?.dex[id]
    }

    private func attributeText(_ species: Species) -> String {
        let values = species.reference?.attributes ?? [species.attribute]
        return values.isEmpty ? l("资料未记载") : values.map { l($0.rawValue) }.joined(separator: " / ")
    }

    private func referencePanel(_ reference: SpeciesReference) -> some View {
        VStack(alignment: .leading,spacing: 8) {
            Text(l(reference.sourceKind == "official" ? "官方图鉴" : reference.sourceKind == "mixed" ? "官方图鉴＋社区补充" : "社区资料")).font(.caption.bold())
                .accessibilityIdentifier("speciesReferenceKind")
            Text(reference.sourceName).font(.caption)
            if reference.matchType != "exact" { Text(l("同种角色资料")).font(.caption2) }
            Text(l("来源所列招式")).font(.caption.bold())
            if reference.moves.isEmpty { Text(l("资料未记载")).font(.caption) }
            ForEach(reference.moves,id: \.self) { move in Text(move).font(.caption) }
            Text(l("招式名称来自角色资料；伤害与演出使用本游戏规则。"))
                .font(.caption2).foregroundStyle(Palette.muted)
            if !reference.note.isEmpty { Text(reference.note).font(.caption2).foregroundStyle(Palette.muted) }
            if let url = URL(string: reference.source) { Link(l("资料来源"),destination: url) }
            ForEach(reference.additionalSources,id: \.self) { source in
                if let url = URL(string: source) { Link(l("补充资料"),destination: url) }
            }
        }.frame(maxWidth: .infinity,alignment: .leading)
    }

}

struct EvolutionTreeView: View {
    @Environment(\.gameLanguage) private var uiLanguage
    private func l(_ source: String) -> String { GameLocalization.text(source,language: uiLanguage) }

    let species: [Species]
    @State private var zoom: CGFloat = 1
    @GestureState private var gestureZoom: CGFloat = 1
    private var effectiveZoom: CGFloat { min(2,max(0.5,zoom*gestureZoom)) }
    private func origin(_ s: Species) -> CGPoint {
        let peers = species.filter { $0.stage == s.stage }.sorted { $0.id < $1.id }
        return CGPoint(x: CGFloat(max(0,s.stage.order-1))*165+8,y: CGFloat(peers.firstIndex(where: { $0.id == s.id }) ?? 0)*100+8)
    }
    var body: some View {
        ScrollView([.horizontal,.vertical]) {
            ZStack(alignment: .topLeading) {
                Canvas { context,_ in
                    for s in species {
                        let source = origin(s)
                        for rule in s.evolutions {
                            if let target = species.first(where: { $0.id == rule.target }) {
                                let end = origin(target)
                                var path = Path()
                                path.move(to: CGPoint(x: source.x+135,y: source.y+36))
                                path.addLine(to: CGPoint(x: end.x,y: end.y+36))
                                context.stroke(path,with: .color(Palette.mint.opacity(0.4)),lineWidth: 1)
                            }
                        }
                    }
                }
                ForEach(species) { s in
                    VStack(alignment: .leading,spacing: 5) {
                        Text(l(s.name)).font(.system(.caption,design: .monospaced,weight: .bold)).foregroundStyle(Palette.mint)
                        Text(l(s.stage.rawValue.uppercased())).font(.system(size: 9,design: .monospaced)).foregroundStyle(Palette.muted)
                    }.frame(width: 115,height: 50,alignment: .leading).padding(10)
                        .background(Palette.background,in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.line,lineWidth: 1))
                        .offset(x: origin(s).x,y: origin(s).y)
                }
            }.frame(width: 835,height: 320,alignment: .topLeading)
                .scaleEffect(effectiveZoom,anchor: .topLeading)
                .frame(width: 835*effectiveZoom,height: 320*effectiveZoom,alignment: .topLeading)
        }.frame(height: 290)
            .simultaneousGesture(MagnifyGesture().updating($gestureZoom) { value,state,_ in state = value.magnification }
                .onEnded { value in zoom = min(2,max(0.5,zoom*value.magnification)) })
            .accessibilityLabel(l("可缩放的原创进化路线图"))
    }
}
