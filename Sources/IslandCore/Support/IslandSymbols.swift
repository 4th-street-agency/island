/// SF Symbols shared by more than one place, so a change of icon is one line (round 8, 2026-10-01).
public enum IslandSymbols {
    /// Screen breaks everywhere they show: the island, the peeks, the Breaks page and header button, the break
    /// screen and the Breaks page in Settings. A steaming cup; the eye it replaced felt intense.
    public static let screenBreak = "cup.and.heat.waves.fill"

    /// Keep awake: a sun, filled while it is on, so it never looks like the break's cup.
    public static func keepAwake(on: Bool) -> String { on ? "sun.max.fill" : "sun.max" }
}
