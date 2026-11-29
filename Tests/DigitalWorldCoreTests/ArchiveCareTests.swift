import XCTest
@testable import DigitalWorldCore

final class ArchiveCareTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_800_446_400)

    func testEveryUploadedCharacterCanBeAdoptedFedAndSaved() throws {
        let database = try ContentDatabase.bundled()
        let roster = database.species.filter { $0.devices.contains(ArchiveCareEngine.deviceID) }
        XCTAssertEqual(roster.count, 844)
        let store = SaveStore(directory: URL(fileURLWithPath: "/unused"), database: database)
        for species in roster {
            var game = try ArchiveCareEngine.adopt(species.id, database: database, at: noon)
            XCTAssertEqual(game.pet.speciesID, species.id)
            XCTAssertFalse(game.pet.isEgg)
            XCTAssertEqual(game.dex[species.id], .raised)
            try GameEngine.perform(.feed("meat"), state: &game, database: database, at: noon)
            XCTAssertEqual(game.pet.stats.meals, 1)
            let restored = try store.decode(store.encode(game)).state
            XCTAssertEqual(restored.pet.id, game.pet.id)
            XCTAssertEqual(restored.pet.speciesID, species.id)
        }
    }

    func testRebirthPreservesSelectedArchiveFormAndPriorIdentity() throws {
        let database = try ContentDatabase.bundled()
        let species = try XCTUnwrap(database.species.first { $0.name == "Agumon (Black) X" })
        var game = try ArchiveCareEngine.adopt(species.id, database: database, at: noon)
        let oldID = game.pet.id
        game.pets[0].life = .dead
        try GameEngine.perform(.rebirth("founder"), state: &game, database: database, at: noon)
        XCTAssertEqual(game.pet.speciesID, species.id)
        XCTAssertNotEqual(game.pet.id, oldID)
        XCTAssertFalse(game.pet.isEgg)
        XCTAssertEqual(game.pets.first { $0.id == oldID }?.life, .dead)
        XCTAssertEqual(game.dex[species.id], .raised)
        try database.validateSave(game)
    }

    func testArchiveTrainingBattleAndOfflineCareUseRealEngines() throws {
        let database = try ContentDatabase.bundled()
        let species = try XCTUnwrap(database.species.first { $0.name == "Agumon (Black) X" })
        var game = try ArchiveCareEngine.adopt(species.id, database: database, at: noon)
        try TrainingEngine.begin(&game, at: noon)
        let session = try XCTUnwrap(game.training)
        for offset in [0.72, 2.72, 4.72] {
            _ = try TrainingEngine.tap(&game, sessionID: session.id, at: noon.addingTimeInterval(offset))
        }
        XCTAssertEqual(game.pet.stats.trainingAttempts, 1)
        _ = try BattleEngine.fight(&game, opponentID: "agumon", database: database, at: noon.addingTimeInterval(5))
        XCTAssertEqual(game.pet.stats.battles, 1)
        try TimeEngine.advance(&game, to: noon.addingTimeInterval(7200), database: database)
        XCTAssertEqual(game.pet.activeMinutes, 120)
        XCTAssertGreaterThan(game.pet.stats.waste, 0)
        try database.validateSave(game)
        XCTAssertThrowsError(try ArchiveCareEngine.adopt("unknown-species", database: database, at: noon))
    }
}

final class ArchiveAccessTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_800_446_400)

    func testArchiveStagesAndGrowthRoutesArePopulated() throws {
        let db = try ContentDatabase.bundled()
        let roster = db.species.filter { $0.devices.contains(ArchiveCareEngine.deviceID) }
        XCTAssertEqual(roster.count, 844)
        XCTAssertFalse(roster.contains { $0.stage == .unclassified })
        XCTAssertEqual(roster.filter { $0.stage == .unknown }.count, 2)
        XCTAssertEqual(roster.filter { $0.stage == .none }.count, 1)
        XCTAssertEqual(roster.first { $0.name == "Agumon (Black) X" }?.stage, .rookie)
        XCTAssertEqual(roster.first { $0.name == "Zephagamon ACE" }?.stage, .mega)
        XCTAssertGreaterThan(roster.reduce(0) { $0 + $1.evolutions.count }, 2000)
        let botamon = try XCTUnwrap(roster.first { $0.name == "Botamon" })
        var game = try ArchiveCareEngine.adopt(botamon.id, database: db, at: noon)
        let identity = game.pet.id
        try TimeEngine.advance(&game, to: noon.addingTimeInterval(3600), database: db)
        XCTAssertEqual(try db.species(game.pet.speciesID).stage, .baby2)
        XCTAssertEqual(game.pet.id, identity)
        XCTAssertEqual(game.pet.evolutionHistory.count, 2)
        try db.validateSave(game)
    }

    func testAll844CharactersCanBeSelectedFromAColorSandbox() throws {
        let db = try ContentDatabase.bundled()
        let original = try DeviceRegistry.newGame(database: db, deviceID: "dmc-ver2", eggID: "dmc-v2-egg", now: noon)
        for species in db.species where species.devices.contains(ArchiveCareEngine.deviceID) {
            var game = original
            game.sessionStyle = .sandbox
            game.developerModifiedAt = noon
            try DeveloperEngine.perform(.selectSpecies(species.id), state: &game, database: db, at: noon)
            XCTAssertEqual(game.pet.speciesID, species.id)
            XCTAssertEqual(game.deviceID, ArchiveCareEngine.deviceID)
            XCTAssertEqual(game.playStyle, .sandbox)
            XCTAssertNil(game.dmc)
            XCTAssertNil(game.pet.dmc)
            try GameEngine.perform(.feed("meat"), state: &game, database: db, at: noon)
            XCTAssertEqual(game.pet.stats.meals, 1)
            try db.validateSave(game)
        }
        XCTAssertEqual(original.deviceID, "dmc-ver2")
        XCTAssertTrue(original.pet.isEgg)
    }

    func testCrossProfileSandboxPreservesOriginBackupAndArchiveRestore() throws {
        let db = try ContentDatabase.bundled()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = DeviceLibraryStore(directory: folder, database: db)
        var index = DeviceLibraryIndex()
        let formalGame = try DeviceRegistry.newGame(database: db, deviceID: "dmc-ver2", eggID: "dmc-v2-egg", now: noon)
        let formal = try library.add(formalGame, to: &index, at: noon)
        var sandbox = formalGame
        sandbox.sessionStyle = .sandbox; sandbox.developerModifiedAt = noon
        let snapshot = sandbox
        let selected = try XCTUnwrap(db.species.first { $0.name == "Agumon (Black) X" })
        try DeveloperEngine.perform(.selectSpecies(selected.id), state: &sandbox, database: db, at: noon)
        let slot = try library.add(sandbox, to: &index, at: noon, sourceSlotID: formal.id, developerBackup: snapshot)
        XCTAssertEqual(try library.loadIndex(), index)
        XCTAssertEqual(index.formalSource(for: slot.id)?.id, formal.id)
        XCTAssertEqual(try library.store(for: formal).load()?.state, formalGame)
        let backup = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: library.store(for: slot).directory,
            includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("world.before-developer.") })
        XCTAssertEqual(try library.store(for: slot).decode(Data(contentsOf: backup)).state, snapshot)
        let archive = try DeviceArchive.capture(index: index, library: library, at: noon)
        _ = try DeviceArchive.decode(archive.encode(), library: library)
    }

    func testFormalArchiveCareContributesToCrossDeviceCollection() throws {
        let db = try ContentDatabase.bundled()
        let species = try XCTUnwrap(db.species.first { $0.name == "Agumon (Black) X" })
        let game = try ArchiveCareEngine.adopt(species.id, database: db, at: noon)
        XCTAssertEqual(CollectionManager.entries(in: [game]).first { $0.id == species.id }?.discovery, .raised)
        var sandbox = game; sandbox.sessionStyle = .sandbox; sandbox.developerModifiedAt = noon
        XCTAssertTrue(CollectionManager.entries(in: [sandbox]).isEmpty)
    }
}

final class ArchiveReferenceTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_800_446_400)

    func testAllUploadedCharactersHaveAttributedReferenceFields() throws {
        let db = try ContentDatabase.bundled()
        let roster = db.species.filter { $0.devices.contains(ArchiveCareEngine.deviceID) }
        XCTAssertEqual(roster.count, 844)
        for species in roster {
            let reference = try XCTUnwrap(species.reference, species.name)
            XCTAssertEqual(URL(string: reference.source)?.scheme, "https")
            XCTAssertEqual(species.attribute, reference.attributes.first ?? .unknown)
            XCTAssertEqual(species.specialMove, reference.moves.first ?? "普通攻击（养成规则）")
            XCTAssertFalse(reference.sourceName.isEmpty)
            XCTAssertFalse(species.type == "数码兽")
            XCTAssertFalse(species.specialMove == "通用攻击")
        }
        XCTAssertGreaterThan(roster.filter { !($0.reference?.attributes.isEmpty ?? true) }.count, 800)
        XCTAssertGreaterThan(roster.filter { !($0.reference?.moves.isEmpty ?? true) }.count, 800)
        try db.validate()
    }

    func testExactFormsAndSpecialStagesDoNotInheritTheWrongCharacter() throws {
        let db = try ContentDatabase.bundled()
        func character(_ name: String) throws -> Species {
            try XCTUnwrap(db.species.first { $0.name == name && $0.devices.contains(ArchiveCareEngine.deviceID) }, "缺少图集角色：\(name)")
        }
        let blackX = try character("Agumon (Black) X")
        XCTAssertEqual(blackX.attribute, .virus)
        XCTAssertEqual(blackX.specialMove, "BB Burner")
        XCTAssertEqual(try character("Greymon").reference?.source.components(separatedBy: "=").last, "greymon-first")
        XCTAssertEqual(try character("Greymon (2010)").reference?.source.components(separatedBy: "=").last, "greymon")
        XCTAssertEqual(try character("Metal Greymon").reference?.source.components(separatedBy: "=").last, "metalgreymon-v")
        XCTAssertEqual(try character("Magnamon").stage, .armor)
        XCTAssertEqual(try character("Beowolfmon").stage, .hybrid)
        XCTAssertEqual(try character("Beowolfmon").attribute, .variable)
        XCTAssertEqual(try character("Huanglongmon").attribute, .noData)
    }

    func testUnrecordedFactsAndMultipleAttributesRemainExplicit() throws {
        let db = try ContentDatabase.bundled()
        let holy = try XCTUnwrap(db.species.first { $0.name == "Holy Digitamamon" })
        XCTAssertEqual(holy.type, "资料未记载")
        XCTAssertEqual(holy.reference?.missingFields, ["attribute", "type"])
        XCTAssertEqual(holy.specialMove, "Holy Dream")
        let santa = try XCTUnwrap(db.species.first { $0.name == "Santa Agumon" })
        XCTAssertEqual(santa.reference?.moves, [])
        XCTAssertEqual(santa.specialMove, "普通攻击（养成规则）")
        let mother = try XCTUnwrap(db.species.first { $0.name == "Mother D-Reaper" })
        XCTAssertTrue(mother.matchesAttribute(.none))
        XCTAssertTrue(mother.matchesAttribute(.virus))
        XCTAssertEqual(BattleEngine.multiplier(attacker: mother.attribute, defender: .vaccine), 1)
        for attribute in [Attribute.variable, .none, .noData] {
            XCTAssertEqual(BattleEngine.multiplier(attacker: attribute, defender: .virus), 1)
            XCTAssertEqual(BattleEngine.multiplier(attacker: .vaccine, defender: attribute), 1)
        }
    }

    func testReferenceMoveNameAndAttributeAreUsedByTheActualBattle() throws {
        let db = try ContentDatabase.bundled()
        let blackX = try XCTUnwrap(db.species.first { $0.name == "Agumon (Black) X" })
        var game = try ArchiveCareEngine.adopt(blackX.id, database: db, at: noon)
        game.rng = 12345
        let battle = try BattleEngine.fight(&game, opponentID: blackX.id, database: db, at: noon)
        XCTAssertTrue(battle.log.contains { $0.contains("BB Burner") })
        XCTAssertEqual(BattleEngine.multiplier(attacker: blackX.attribute, defender: .data), 1.25)
        XCTAssertEqual(game.pet.stats.battles, 1)
    }
}
