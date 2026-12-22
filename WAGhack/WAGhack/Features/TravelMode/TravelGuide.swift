import Foundation
import SwiftData

@MainActor
enum TravelGuide {
    static func load(for area: Municipality, context: ModelContext) throws -> TravelAttributes.Guide {
        let prefecture = area.prefectureCode
        var areas = Municipality.summaryDescriptor()
        areas.predicate = #Predicate { $0.prefectureCode == prefecture }
        let visits = FetchDescriptor<SavedPlace>(predicate: #Predicate { $0.municipality?.prefectureCode == prefecture })
        let summary = ExplorationProgressCalculator().summarize(
            models: try context.fetch(areas), savedPlaces: try context.fetch(visits)
        )
        let story = area.historyTrivia
        let hasStory = TriviaShareCardContent.isShareableLegend(story)
        return TravelAttributes.Guide(
            code: area.code, isRecorded: summary.prefectures.first?.visitedCodes.contains(area.code) == true,
            percentage: summary.progress.percentageText,
            highlight: excerpt(area.famousThingsTrivia, limit: 64),
            legend: hasStory ? excerpt(story, limit: 72) : nil,
            progress: summary.progress.fraction
        )
    }

    private static func excerpt(_ text: String, limit: Int) -> String {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        let sentence = line.firstIndex(of: "。").map { String(line[...$0]) } ?? line
        guard sentence.count > limit else { return sentence }
        return String(sentence.prefix(limit - 1)) + "…"
    }
}
