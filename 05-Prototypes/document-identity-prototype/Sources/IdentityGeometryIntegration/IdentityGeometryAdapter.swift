import DocumentIdentityPrototype
import GeometryReferenceContract

/// Product-style integration specializes Geometry's generic references with stable Document entity IDs.
public enum IdentityGeometryAdapter {
    public static func circle(center: EntityID, through: EntityID) -> CircleDefinition<EntityID> {
        CircleDefinition(center: PointReference(center), through: PointReference(through))
    }
}
