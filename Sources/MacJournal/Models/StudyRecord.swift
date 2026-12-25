import Foundation

struct StudyDayRecord: Identifiable, Codable {
    var id: UUID
    var date: Date
    var englishGoal: Int
    var englishCompleted: Int
    var mathGoal: Int
    var mathCompleted: Int

    init(
        id: UUID = UUID(),
        date: Date,
        englishGoal: Int = 0,
        englishCompleted: Int = 0,
        mathGoal: Int = 0,
        mathCompleted: Int = 0
    ) {
        self.id = id
        self.date = date
        self.englishGoal = englishGoal
        self.englishCompleted = englishCompleted
        self.mathGoal = mathGoal
        self.mathCompleted = mathCompleted
    }
}

struct PracticeTestRecord: Identifiable, Codable {
    var id: UUID
    var date: Date
    var name: String
    var targetScore: Double
    var actualScore: Double

    init(
        id: UUID = UUID(),
        date: Date,
        name: String,
        targetScore: Double,
        actualScore: Double
    ) {
        self.id = id
        self.date = date
        self.name = name
        self.targetScore = targetScore
        self.actualScore = actualScore
    }
}
