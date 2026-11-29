import SwiftUI
import DigitalWorldCore

@MainActor
final class WorldViewModel: ObservableObject {
    @Published var state: GameState?
    @Published var lcd = DeviceInputRouter()
    @Published var lcdNotice: String?
    @Published var lcdSkipRequest = 0
    @Published var lcdBattleFinished = false
    @Published var message = "欢迎来到数码世界"
    @Published var alert: String?
    @Published var fatalError: String?
    @Published var animation = "idle"
    @Published var feedingFoodID = "meat"
    var isFeeding: Bool { animation == "eat" || animation == "refuse" }
    var feedingDuration: Double {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-slow-care") { return 8 }
        #endif
        return 2.4
    }
    @Published var lastBattle: BattleRecord?
    @Published var encounter: String?
    @Published var trainingScore: Int?
    @Published var lastQuest: DMCQuestResult?
    @Published private(set) var previousProfileBackupURL: URL?
    @Published private(set) var developerUnlocked = false
    @Published var developerBackupURL: URL?
    @Published var developerNotice = ""
    @Published var developerError: String?
    private var developerSnapshotCreated = false
    private(set) var database: ContentDatabase?
    var store: SaveStore?
    var library: DeviceLibraryStore?
    @Published var libraryIndex = DeviceLibraryIndex()
    @Published var collectionEntries: [DigidexEntry] = []
    private var lastPersist = Date.distantPast
    let audioAssets: OriginalAudioAssetManager
    lazy var audio = OriginalAudioPlayer(manager: audioAssets)
    private var hasPlayedPowerOn = false
    private let notifications = NotificationCoordinator()
    let cloud = CloudBackupCoordinator()
    private var animationTask: Task<Void, Never>?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        #if DEBUG
        let testing = ProcessInfo.processInfo.arguments.contains("--ui-testing")
        let audioFolder = testing ? "OriginalAudio-UITests-" + UUID().uuidString : "OriginalAudio"
        let audioDefaults = testing ? UserDefaults(suiteName: audioFolder)! : .standard
        #else
        let audioFolder = "OriginalAudio"
        let audioDefaults = UserDefaults.standard
        #endif
        audioAssets = OriginalAudioAssetManager(directory: appSupport.appendingPathComponent(audioFolder), defaults: audioDefaults)
        do {
            let content = try ContentDatabase.bundled()
            database = content
            let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            var directory = base.appendingPathComponent("DigitalWorld", isDirectory: true)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
                directory = base.appendingPathComponent("DigitalWorld-UITests", isDirectory: true)
                try? FileManager.default.removeItem(at: directory)
            }
            #endif
            let libraryStore = DeviceLibraryStore(directory: directory,database: content)
            library = libraryStore; libraryIndex = try libraryStore.loadIndex()
            var persistence = SaveStore(directory: directory,database: content)
            if let slot = libraryIndex.slots.first(where: { $0.id == libraryIndex.activeID }) { persistence = libraryStore.store(for: slot) }
            store = persistence
            developerBackupURL = (try? FileManager.default.contentsOfDirectory(at: persistence.directory,includingPropertiesForKeys: [.contentModificationDateKey]))?
                .filter { $0.lastPathComponent.hasPrefix("world.before-developer.") && $0.pathExtension == "json" }
                .max { a,b in
                    ((try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) <
                    ((try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
                }
            previousProfileBackupURL = (try? FileManager.default.contentsOfDirectory(at: persistence.directory,includingPropertiesForKeys: [.contentModificationDateKey]))?
                .filter { $0.lastPathComponent.hasPrefix("world.before-restore.") && $0.pathExtension == "json" }
                .max { a,b in
                    let left = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let right = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return left < right
                }
            if let loaded = try persistence.load() {
                state = loaded.state
                if loaded.recoveredBackup { message = "主存档损坏，已恢复上次备份；损坏文件将保留。" }
                else if loaded.migrated { message = "存档已完成版本升级" }
                else { message = "欢迎回来，伙伴一直在成长" }
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-hatched") || ProcessInfo.processInfo.arguments.contains("--ui-testing-legacy") {
                let legacy = ProcessInfo.processInfo.arguments.contains("--ui-testing-legacy")
                var test = try DeviceRegistry.newGame(database: content, deviceID: legacy ? "ultimate-lab" : "dmc-ver1", eggID: legacy ? "founder" : "dmc-v1-egg",
                                                      now: Date(), timeZone: TimeZone.current.identifier)
                test.pets[0].isEgg = false; test.pets[0].speciesID = "agumon"
                test.pets[0].evolutionHistory = ["botamon", "koromon", "agumon"]
                test.dex["agumon"] = .raised
                test.pets[0].stats.weight = 20; test.pets[0].stats.dp = 20
                if !legacy {
                    test.pets[0].dmc!.hungerHearts = 3; test.pets[0].dmc!.strengthHearts = 4
                    test.pets[0].stats.fullness = 75; test.pets[0].stats.strength = 100
                    // Keep the original fixture awake regardless of CI wall-clock hour.
                    test.pets[0].dmc!.awakeUntil = Date().addingTimeInterval(3600)
                }
                if ProcessInfo.processInfo.arguments.contains("--ui-testing-quest") {
                    test.rng = 1; test.developerModifiedAt = test.highWatermark
                    test.pets[0].developerTuning = DeveloperTuning()
                    test.pets[0].developerTuning!.power = 1_000_000
                }
                test.homeTimeZone = "UTC"
                if ProcessInfo.processInfo.arguments.contains("--ui-testing-feed-refusal") {
                    test.pets[0].dmc?.hungerHearts = 4; test.pets[0].dmc?.meatBeyondFull = 10
                    test.pets[0].stats.fullness = 100
                }
                state = test
            }
            #endif
            if var current = state,libraryIndex.activeID == nil {
                var origin: UUID?
                if current.developerModifiedAt != nil {
                    current.sessionStyle = .sandbox
                    if let url = developerBackupURL,var original = try? persistence.decode(Data(contentsOf: url)).state,
                       original.deviceID == current.deviceID,original.developerModifiedAt == nil {
                        original.sessionStyle = .enhanced
                        origin = try libraryStore.add(original,to: &libraryIndex,at: Date()).id
                    }
                }
                let slot = try libraryStore.add(current,to: &libraryIndex,at: Date(),sourceSlotID: origin)
                state = current; store = libraryStore.store(for: slot)
            }
            refreshCollection()
            if state != nil { refresh(forceSave: true) }
        } catch {
            fatalError = error.localizedDescription
        }
    }

    var simulationDate: Date { state.map { SandboxEngine.date(for: $0,wallTime: Date()) } ?? Date() }
    var species: Species? { state.flatMap { try? database?.species($0.pet.speciesID) } }
    var exportURL: URL? { store?.primaryURL }
    var display: DisplayMode { state?.settings.display ?? .color }
    var isOriginal: Bool { state.map { DeviceRegistry.isColor($0.deviceID) } ?? false }
    var hatchRemainingSeconds: Int {
        guard let care = state?.pet.dmc else { return 0 }
        return max(0,Int(ceil(care.eggStartedAt.addingTimeInterval(8).timeIntervalSince(simulationDate))))
    }
    var callMessage: String {
        guard let p = state?.pet, let c = p.dmc else { return "没有呼叫" }
        var calls: [String] = []
        if c.hungerCall != nil { calls.append("空腹：请喂肉") }
        if c.strengthCall != nil { calls.append("力量不足：请训练或喂蛋白质") }
        if c.sleepCall != nil { calls.append("正在睡觉：请关灯") }
        if p.stats.injured { calls.append("受伤：请治疗") }
        return calls.isEmpty ? "目前没有养成呼叫" : calls.joined(separator: "\n")
    }
    var hasCall: Bool {
        guard let p = state?.pet, let c = p.dmc else { return false }
        return c.hungerCall != nil || c.strengthCall != nil || c.sleepCall != nil
    }
    var hatchRemainingMinutes: Int {
        guard let game = state, let egg = try? database?.egg(game.pet.eggID) else { return 0 }
        return max(0,egg.hatchMinutes-game.pet.stageMinutes)
    }
    var animationName: String {
        guard let p = state?.pet else { return "idle" }
        if p.life == .dead { return "death" }
        if p.sleeping { return "sleep" }
        if animation != "idle" { return animation }
        if p.stats.injured { return "injured" }
        if p.stats.fullness < 20 { return "hungry" }
        if p.stats.sick { return "sad" }
        return "idle"
    }
    func start(eggID: String) {
        guard fatalError == nil else { return }
        createDevice(DMCV1Engine.deviceID)
        message = "Ver.1 孵化已开始 · 8 秒后诞生"; play("happy")
    }
    func refresh(now: Date = Date(), forceSave: Bool = false) {
        guard var game = state, let database, fatalError == nil else { return }
        do {
            let previous = game.pet
            let result = try TimeEngine.advance(&game, to: SandboxEngine.date(for: game,wallTime: now), database: database)
            state = game
            syncAudio()
            if previous.speciesID != game.pet.speciesID && game.dex[game.pet.speciesID] == .raised { emitAudio(.digidexCollected) }
            careAudio(previous: previous, current: game.pet)
            if previous.sleeping && !game.pet.sleeping && game.pet.life == .alive { play("wake") }
            if result.clockReversed { message = "检测到设备时间倒退，请恢复正确时间" }
            else if result.deaths > 0 { message = "伙伴回归数据，记录已保留"; emitAudio(.death); play("defeat") }
            else if result.evolutions > 0 { message = "伙伴进化了！"; playEvolution() }
            else if result.hatchings > 0 { message = "新生命诞生，开始照顾它吧"; audio.careSequence([.eggHatches, .birth]); play("happy") }
            if forceSave || now.timeIntervalSince(lastPersist) >= 60 { persist() }
            cloud.upload(model: self,force: false)
        } catch { alert = error.localizedDescription }
    }
    func care(_ action: CareAction) {
        let previous = state?.pet
        guard command({ game, content, now in try GameEngine.perform(action, state: &game, database: content, at: now) }) else {
            if case .feed = action { emitAudio(.refuseFood) }
            return
        }
        switch action {
        case .feed(let food):
            feedingFoodID = food; message = "喂食完成"; play("eat")
            var cues: [AudioEvent] = [.feeding]
            if food == "meat" { cues.append(.eatMeat) }
            if food == "protein" { cues.append(.eatPill) }
            if let previous, previous.stats.fullness < 100, state?.pet.stats.fullness == 100 { cues.append(.full) }
            audio.careSequence(cues)
        case .clean: message = "环境清理完成"; emitAudio(.cleanWaste); play("clean")
        case .medicine: message = "治疗完成"; emitAudio(.treatment); play("medicine")
        case .lights(let off): message = off ? "灯光已关闭" : "灯光已开启"; if off { emitAudio(.lightsOff) }
        case .rest(let rest): message = rest ? "休息中，恢复能量" : "已结束手动休息；作息时间内仍会睡眠"
        case .freeze(let frozen): message = frozen ? "成长已暂停" : "成长已恢复"
        case .rebirth: message = "新数码蛋开始孵化"; audio.careSequence([.rebirth, .eggAppears]); play("happy")
        case .selectPet: message = "已切换查看的伙伴"
        }
    }
    func beginTraining() {
        trainingScore = nil
        if command({ game, _, now in try TrainingEngine.begin(&game, at: now) }) { emitAudio(.trainingStart) }
    }
    func originalTraining(_ choice: String) {
        guard command({ game, content, now in
            trainingScore = try DMCV1Engine.train(&game,choice: choice,database: content,at: now)
        }) else { return }
        emitAudio(trainingScore.map { $0 >= 3 ? .trainingSuccess : .trainingFailure } ?? .attack)
        play(trainingScore.map { $0 >= 3 ? "victory" : "sad" } ?? "attack")
    }
    func openCareCommand() {
        guard isOriginal, state?.pet.isEgg == false, state?.pet.life == .alive else { return }
        command { game, _, now in try DMCV1Engine.wake(&game,at: now) }
    }
    func quest(_ area: Int) {
        lastQuest = nil
        var pending: DMCQuestResult?
        if command({ game,content,now in pending = try DMCV1Engine.quest(&game,areaID: area,database: content,at: now) }) { lastQuest = pending }
        if let result = lastQuest {
            message = result.cleared ? "\(result.area.name) 通关" : "挑战结束，下次从本区首战重新开始"
            play(result.cleared ? "victory" : "hit")
        }
    }
    func swapBackup() {
        command { game, _, now in try DMCV1Engine.swapBackup(&game,at: now) }
    }
    func selectBackground(_ id: String) {
        command { game, _, _ in
            guard game.dmc?.backgrounds.contains(id) == true else { throw GameError.cannotAct("背景尚未解锁") }
            game.dmc!.selectedBackground = id
        }
    }
    func startOriginalProfile() {
        guard let database, let current = state, !isOriginal else { return }
        do {
            var candidate = try DeviceRegistry.newGame(database: database,deviceID: "dmc-ver1",eggID: "dmc-v1-egg",now: Date(),timeZone: TimeZone.current.identifier)
            candidate.settings = current.settings
            restoreBackup(candidate)
            message = "旧档已独立备份，开始 Ver.1 养成"
        } catch { alert = error.localizedDescription }
    }
    @discardableResult func unlockDeveloper(_ code: String) -> Bool {
        developerError = nil
        guard code == "0313" else { developerError = "访问码不正确"; return false }
        if state == nil { start(eggID: "dmc-v1-egg") }
        guard state != nil, fatalError == nil else { developerError = "当前存档不可用"; return false }
        if !isSandbox { enterSandbox() }
        guard isSandbox else { developerError = "无法创建独立Sandbox档案"; return false }
        developerUnlocked = true; developerSnapshotCreated = false; developerNotice = "开发测试已解锁"
        return true
    }
    func lockDeveloper() {
        developerUnlocked = false; developerSnapshotCreated = false; developerError = nil; developerNotice = ""
    }
    @discardableResult func developer(_ action: DeveloperAction) -> Bool {
        developerError = nil
        guard developerUnlocked, let current = state, let database, let store else {
            developerError = "请先解锁开发测试入口"; return false
        }
        do {
            let now = simulationDate
            var next = current
            try DeveloperEngine.perform(action,state: &next,database: database,at: now)
            if !developerSnapshotCreated {
                let url = store.directory.appendingPathComponent("world.before-developer.\(UUID().uuidString).json")
                try FileManager.default.createDirectory(at: store.directory,withIntermediateDirectories: true)
                try store.encode(current).write(to: url,options: .atomic)
                developerBackupURL = url; developerSnapshotCreated = true
            }
            if next.deviceID != current.deviceID {
                guard let library else { throw GameError.invalidData("设备档案不可用") }
                let source = libraryIndex.activeID.flatMap { libraryIndex.formalSource(for: $0)?.id }
                let snapshot = try developerBackupURL.map { try store.decode(Data(contentsOf: $0)).state } ?? current
                let slot = try library.add(next, to: &libraryIndex, at: now, sourceSlotID: source, developerBackup: snapshot)
                install(next, slot: slot)
                developerUnlocked = true
                developerSnapshotCreated = true
            } else {
                try store.save(next)
                state = next
            }
            lastPersist = now; lastQuest = nil; lastBattle = nil; trainingScore = nil
            syncAudio()
            switch action {
            case .selectSpecies(let id): developerNotice = "已指定 \((try database.species(id)).nameSC)"
            case .grantItem(let id,let amount): developerNotice = "已发放 \(amount) × \(id)"
            case .edit: developerNotice = "数值已保存"
            }
            message = "开发测试修改已保存"; feedbackTap(); return true
        } catch { developerError = error.localizedDescription; return false }
    }
    func restoreDeveloperBackup() {
        developerError = nil
        guard developerUnlocked,isSandbox,let url = developerBackupURL,let store else { developerError = "没有可恢复的Sandbox调试备份"; return }
        do {
            var candidate = try store.decode(Data(contentsOf: url)).state
            candidate.sessionStyle = .sandbox
            candidate.developerModifiedAt = candidate.developerModifiedAt ?? candidate.highWatermark
            if let database { try TimeEngine.advance(&candidate,to: SandboxEngine.date(for: candidate,wallTime: Date()),database: database) }
            if candidate.deviceID != state?.deviceID {
                guard let library else { throw GameError.invalidData("设备档案不可用") }
                let source = libraryIndex.activeID.flatMap { libraryIndex.formalSource(for: $0)?.id }
                let slot = try library.add(candidate, to: &libraryIndex, at: Date(), sourceSlotID: source)
                install(candidate, slot: slot)
                developerUnlocked = true
            } else {
                try store.save(candidate)
                state = candidate
            }
            lastPersist = Date(); lastQuest = nil; lastBattle = nil; trainingScore = nil
            syncAudio()
            developerNotice = "已恢复调试前存档"; message = developerNotice
        } catch { developerError = "恢复失败：\(error.localizedDescription)" }
    }
    func restorePreviousProfile() {
        guard let url = previousProfileBackupURL else { return }
        do { restoreBackup(try inspectBackup(url)) }
        catch { alert = "旧档校验失败：\(error.localizedDescription)" }
    }
    func tapTraining() {
        command { game, _, now in
            guard let id = game.training?.id else { throw GameError.cannotAct("请先开始训练") }
            trainingScore = try TrainingEngine.tap(&game, sessionID: id, at: now)
        }
        if let trainingScore { emitAudio(trainingScore >= 60 ? .trainingSuccess : .trainingFailure); play(trainingScore >= 60 ? "victory" : "sad") }
        else { play("training") }
    }
    func cancelTraining() {
        command { game, _, _ in game.training = nil }
    }
    func fight(_ opponent: String) {
        var pending: BattleRecord?
        if command({ game,content,now in pending = try BattleEngine.fight(&game,opponentID: opponent,database: content,at: now) }) { lastBattle = pending }
        if let lastBattle { emitAudio(.battleStart); emitAudio(lastBattle.won ? .victory : .defeat); if lastBattle.won { emitAudio(.itemObtained) }; message = lastBattle.won ? "对战胜利 · 恢复食物 +1" : "伙伴受伤，请先治疗"; play(lastBattle.won ? "victory" : "hit") }
    }
    @discardableResult func saveConnection(_ result: ConnectionBattleResult,player: ConnectionFighter,opponent: ConnectionFighter) -> Bool {
        command { game,content,now in _ = try ConnectionEngine.apply(result,player: player,opponent: opponent,state: &game,database: content,at: now) }
    }
    func setDeviceClock(hour: Int,minute: Int) {
        command { game,_,now in try DeviceClock.set(hour: hour,minute: minute,state: &game,at: now) }
    }
    func move(dx: Int, dy: Int) {
        command { game, content, now in
            let result = try AdventureEngine.move(&game, dx: dx, dy: dy, database: content, at: now)
            message = result.message; encounter = result.encounter
        }
        if alert == nil { emitAudio(.mapMove); if encounter != nil { emitAudio(.encounter) } }
    }
    func settings(_ change: (inout Settings) -> Void) {
        guard var game = state else { return }
        change(&game.settings)
        do { try commit(game) } catch { alert = error.localizedDescription }
    }
    func setNotifications(_ enabled: Bool) {
        if !enabled {
            settings { $0.notifications = false }; scheduleNotifications(); return
        }
        Task {
            do {
                let granted = try await notifications.requestAuthorization()
                settings { $0.notifications = granted }
                if granted { scheduleNotifications() }
                else { alert = "通知权限未开启，可在 iOS 设置中修改。养成功能仍可离线使用。" }
            } catch { alert = error.localizedDescription }
        }
    }
    func persist() {
        guard let game = state, let store, fatalError == nil else { return }
        do { try store.save(game); lastPersist = Date(); refreshCollection() }
        catch { alert = "存档写入失败：\(error.localizedDescription)" }
    }
    func scheduleNotifications() {
        guard let database else { return }
        var worlds: [(String,GameState)] = []
        for slot in libraryIndex.slots where slot.style.isFormal {
            if slot.id == libraryIndex.activeID,let game = state { worlds.append((slot.id.uuidString,game)) }
            else if let game = try? library?.store(for: slot).load()?.state { worlds.append((slot.id.uuidString,game)) }
        }
        notifications.schedule(worlds: worlds,database: database)
    }
    func audioContext() -> AudioContext? {
        let device = state?.deviceID ?? DMCV1Engine.deviceID
        return .init(deviceID: device, series: audioAssets.settings(for: device).series,
                     speciesID: state?.pet.isEgg == false ? species?.id : nil,
                     stage: state?.pet.isEgg == true ? Stage.egg.rawValue : species?.stage.rawValue)
    }

    func syncAudio() {
        guard let context = audioContext() else { return }
        if let volume = state?.settings.presentation.volume, audioAssets.settings(for: context.deviceID).volumes[.sfx] == nil {
            audioAssets.update(context.deviceID) { $0.volumes[.sfx] = volume }
        }
        audio.configure(context: context, enabled: state?.settings.sound ?? true)
    }

    func audioActive(_ active: Bool) {
        syncAudio()
        audio.setActive(active)
        if active && !hasPlayedPowerOn {
            hasPlayedPowerOn = true
            emitAudio(.powerOn)
        }
    }

    func emitAudio(_ event: AudioEvent) { audio.emit(event) }

    func feedbackTap() {
        if state?.settings.haptics ?? true { audio.keyFeedback() }
        emitAudio(.keyPress)
    }

    func playEvolution(jogress: Bool = false) {
        guard var context = audioContext() else { return }
        let event: AudioEvent
        if jogress { event = .jogress }
        else if let stage = species?.stage, stage == .mega || stage == .ultra { event = .ultimateEvolution }
        else if species?.stage == .ultimate { event = .superEvolution }
        else { event = .evolution }
        context.evolutionType = event
        syncAudio()
        audio.evolution(context)
        play("evolution")
    }

    private func careAudio(previous: Pet, current: Pet) {
        guard previous.id == current.id else { return }
        if (previous.dmc?.hungerCall == nil && current.dmc?.hungerCall != nil) ||
           (previous.stats.fullness > 0 && current.stats.fullness == 0) { emitAudio(.hunger) }
        if (previous.dmc?.strengthCall == nil && current.dmc?.strengthCall != nil) ||
           (previous.dmc?.sleepCall == nil && current.dmc?.sleepCall != nil) { emitAudio(.attention) }
        if !previous.sleeping && current.sleeping { emitAudio(.sleep) }
        if previous.sleeping && !current.sleeping && current.life == .alive { emitAudio(.wake) }
        if current.stats.waste > previous.stats.waste { emitAudio(.waste) }
        if !previous.stats.sick && current.stats.sick { emitAudio(.sickness) }
        if (previous.stats.sick || previous.stats.injured) && !current.stats.sick && !current.stats.injured { emitAudio(.recovered) }
    }
    func inspectBackup(_ url: URL) throws -> GameState {
        guard let store else { throw GameError.invalidData("内容数据库不可用，无法验证备份") }
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try store.decode(Data(contentsOf: url)).state
    }
    func restoreBackup(_ candidate: GameState) {
        guard let store else { return }
        do {
            if let current = state {
                // Keep a separate copy so autosave rotation cannot erase the pre-import world.
                let preserved = store.directory.appendingPathComponent("world.before-restore.\(UUID().uuidString).json")
                try FileManager.default.createDirectory(at: store.directory,withIntermediateDirectories: true)
                try store.encode(current).write(to: preserved,options: .atomic)
                previousProfileBackupURL = preserved
            }
            if let library {
                var copy = candidate
                if copy.developerModifiedAt != nil { copy.sessionStyle = .sandbox }
                let slot = try library.add(copy,to: &libraryIndex,at: Date())
                install(copy,slot: slot)
            } else { try store.save(candidate); state = candidate }
            fatalError = nil; message = "备份已恢复为独立设备档案，正在结算离线时间"
            refresh(forceSave: true)
        } catch { alert = "恢复失败：\(error.localizedDescription)" }
    }
    @discardableResult func commit(_ game: GameState) throws -> Bool {
        guard let store else { throw GameError.invalidData("存档目录不可用") }
        let oldState = state
        try store.save(game)
        state = game
        lastPersist = Date()
        refreshCollection()
        syncAudio()
        if let prior = oldState?.pet { careAudio(previous: prior, current: game.pet) }
        if let oldState, game.dex.contains(where: { $0.value == .raised && oldState.dex[$0.key] != .raised }) {
            emitAudio(.digidexCollected)
        }
        return true
    }
    @discardableResult private func command(_ operation: (inout GameState,ContentDatabase,Date) throws -> Void) -> Bool {
        alert = nil
        guard var game = state,let database,fatalError == nil else { return false }
        let now = simulationDate
        do {
            try TimeEngine.advance(&game,to: now,database: database)
            guard now >= game.highWatermark else { throw GameError.cannotAct("设备时间早于存档时间，请恢复正确时间") }
        } catch { alert = error.localizedDescription; emitAudio(.error); return false }
        let elapsed = game
        do { try operation(&game,database,now) }
        catch {
            do { try commit(elapsed) } catch { alert = "存档写入失败：\(error.localizedDescription)"; emitAudio(.error); return false }
            alert = error.localizedDescription; emitAudio(.error); return false
        }
        do { try commit(game); return true }
        catch { alert = "存档写入失败：\(error.localizedDescription)"; emitAudio(.error); return false }
    }
    func play(_ value: String) {
        animationTask?.cancel(); animation = value
        animationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(value == "evolution" ? 3 : (value == "eat" || value == "refuse") ? self?.feedingDuration ?? 2.4 : 1.6))
            guard !Task.isCancelled else { return }
            self?.animation = "idle"
        }
    }
}
