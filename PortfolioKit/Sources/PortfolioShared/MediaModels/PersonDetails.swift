import Foundation

/// What a person's page shows of who they are beyond their name and picture, as their server knows it:
/// their biography, and when and where they were born, and when they died.
public struct PersonDetails: Hashable, Sendable {
    public let biography: String?
    /// The day they were born, if known: midnight UTC on that day.
    public let birthDate: Date?
    /// The day they died, if they have and it's known: midnight UTC on that day.
    public let deathDate: Date?
    /// Where they were born, as the server words it: "Honolulu, Hawaii, USA".
    public let birthplace: String?

    public init(biography: String? = nil, birthDate: Date? = nil, deathDate: Date? = nil, birthplace: String? = nil) {
        self.biography = biography
        self.birthDate = birthDate
        self.deathDate = deathDate
        self.birthplace = birthplace
    }
}
