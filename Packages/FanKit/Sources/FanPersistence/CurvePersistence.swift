import FanDomain
import Foundation
import SwiftData

enum FanSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [WindCurveEntity.self]
    }

    @Model
    final class WindCurveEntity {
        @Attribute(.unique) var id: UUID
        var name: String
        var pointsData: Data
        var totalSeconds: Int
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID,
            name: String,
            pointsData: Data,
            totalSeconds: Int,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
            self.name = name
            self.pointsData = pointsData
            self.totalSeconds = totalSeconds
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }
}

enum FanMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [FanSchemaV1.self]
    }

    static var stages: [MigrationStage] { [] }
}

/// Concurrency-safe SwiftData repository isolating non-Sendable `@Model` entities behind `SavedWindCurve` DTOs.
@ModelActor
public actor SwiftDataCurveRepository: CurveRepositoryProtocol {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: FanSchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, migrationPlan: FanMigrationPlan.self, configurations: [config])
    }

    public func fetchAll() async throws -> [SavedWindCurve] {
        let descriptor = FetchDescriptor<FanSchemaV1.WindCurveEntity>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let entities = try modelContext.fetch(descriptor)
        return entities.map { entity in
            let pts = entity.pointsData.map { min(100, Int($0)) }
            return SavedWindCurve(
                id: entity.id,
                name: entity.name,
                points: pts,
                totalSeconds: entity.totalSeconds,
                createdAt: entity.createdAt,
                updatedAt: entity.updatedAt
            )
        }
    }

    public func save(_ curve: SavedWindCurve) async throws {
        let targetId = curve.id
        let descriptor = FetchDescriptor<FanSchemaV1.WindCurveEntity>(
            predicate: #Predicate { $0.id == targetId }
        )
        let rawPoints = Data(curve.points.map { UInt8(clamping: max(0, min(100, $0))) })

        if let existing = try modelContext.fetch(descriptor).first {
            existing.name = curve.name
            existing.pointsData = rawPoints
            existing.totalSeconds = curve.totalSeconds
            existing.updatedAt = Date()
        } else {
            let entity = FanSchemaV1.WindCurveEntity(
                id: curve.id,
                name: curve.name,
                pointsData: rawPoints,
                totalSeconds: curve.totalSeconds,
                createdAt: curve.createdAt,
                updatedAt: curve.updatedAt
            )
            modelContext.insert(entity)
        }
        try modelContext.save()
    }

    public func delete(id: UUID) async throws {
        let descriptor = FetchDescriptor<FanSchemaV1.WindCurveEntity>(
            predicate: #Predicate { $0.id == id }
        )
        if let existing = try modelContext.fetch(descriptor).first {
            modelContext.delete(existing)
            try modelContext.save()
        }
    }
}
