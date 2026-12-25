import Foundation

struct CollegeAppsPlan: Codable, Equatable {
    var current = CollegeApplicationProfile()
    var goal = CollegeApplicationProfile()
}

struct CollegeApplicationProfile: Codable, Equatable {
    var gpa = ""
    var classRank = ""
    var apCount = ""
    var satScore = ""
    var otherTestScores = ""
    var extracurriculars = Array(repeating: "", count: 10)
    var awards = Array(repeating: "", count: 5)
}
