// Minimal UniformTypeIdentifiers stand-in for the Linux type-check.
public struct UTType: Hashable, Sendable {
    public static let pdf = UTType(), epub = UTType()
}
