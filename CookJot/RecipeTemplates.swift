import Foundation

// Add an entry to RecipeTemplates.all; named step keys keep links independent of display text.
struct RecipeTemplate {
    enum Item {
        case knowledge(Kind, String, amount: String = "")
        case result(String)
    }
    struct Step {
        let key: String
        let title: String
        let items: [Item]
        init(_ key: String, _ title: String, _ items: [Item]) {
            self.key = key
            self.title = title
            self.items = items
        }
    }

    let title: String
    let category: String
    let introduction: String
    let note: String
    let steps: [Step]

    func fill(_ draft: Recipe, ifUneditedFrom original: Recipe,
              lookup: (Kind, String) -> KnowledgeItem?) -> Recipe? {
        guard draft.title == title else { return nil }
        var withoutTitle = draft
        withoutTitle.title = original.title
        guard withoutTitle == original else { return nil }

        var previous: [String: RecipeStep] = [:]
        var built: [RecipeStep] = []
        for definition in steps {
            guard !definition.key.isEmpty, previous[definition.key] == nil else { return nil }
            var step = RecipeStep(outputName: definition.title)
            for source in definition.items {
                switch source {
                case let .knowledge(kind, id, amount):
                    guard let item = lookup(kind, id) else { return nil }
                    step.items.append(StepItem(reference: .knowledge(Term(kind, item.id)),
                                               fallbackName: item.name, amount: amount))
                case let .result(key):
                    guard let producer = previous[key], !producer.items.isEmpty else { return nil }
                    step.items.append(StepItem(reference: .output(producer.id), fallbackName: producer.outputName))
                }
            }
            built.append(step)
            previous[definition.key] = step
        }
        var filled = draft
        filled.category = category
        filled.introduction = introduction
        filled.note = note
        filled.steps = built
        guard filled.canSave else { return nil }
        return filled
    }
}

enum RecipeTemplates {
    static let all: [RecipeTemplate] = [
        RecipeTemplate(
            title: "紅酒燉菜",
            category: "燉菜",
            introduction: "三人份，紅酒慢燉的家常豬肉燉菜。",
            note: "豬肉煎香後先盛起，同鍋炒香洋蔥和蒜，再倒紅酒煮。馬鈴薯晚放；蘑菇可在最後加。",
            steps: [
                .init("pork", "煎香豬肉", [
                    .knowledge(.ingredients, "豬梅花肉"), .knowledge(.ingredients, "食用油"),
                    .knowledge(.methods, "煎")
                ]),
                .init("wine", "紅酒底", [
                    .knowledge(.ingredients, "洋蔥"), .knowledge(.ingredients, "蒜頭"),
                    .knowledge(.ingredients, "紅酒"), .knowledge(.methods, "炒"), .knowledge(.methods, "煮")
                ]),
                .init("stew", "紅酒燉肉", [
                    .result("pork"), .result("wine"), .knowledge(.ingredients, "紅蘿蔔"),
                    .knowledge(.ingredients, "無鹽高湯"), .knowledge(.methods, "燉")
                ]),
                .init("finish", "燉好收尾", [
                    .result("stew"), .knowledge(.ingredients, "馬鈴薯"), .knowledge(.methods, "燉")
                ])
            ]
        )
    ]

    static func matching(_ title: String) -> RecipeTemplate? {
        all.first(where: { $0.title == title })
    }
}
