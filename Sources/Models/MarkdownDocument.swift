import Foundation

struct MarkdownDocument: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var bookmark: Data          // security-scoped bookmark to the file
    var addedAt: Date = Date()
    var lastOpenedAt: Date? = nil
}
