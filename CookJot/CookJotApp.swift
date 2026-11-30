import SwiftUI

struct Entry: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let children: [Entry]
    init(_ name: String, _ children: [Entry] = [], id: String? = nil) {
        self.id = id ?? name
        self.name = name
        self.children = children
    }
    var flat: [Entry] { [self] + children.flatMap(\.flat) }
}

struct Shelf: Identifiable {
    var id: String { name }
    let name: String
    let entries: [Entry]
    init(_ name: String, _ entries: [Entry]) {
        self.name = name
        self.entries = entries
    }
}

enum Kind: String, CaseIterable, Codable {
    case ingredients = "食材"
    case preparations = "處理方式"
    case methods = "烹調方式"
    // Keep Codable raw values stable for saved knowledge and recipe references.
    var displayName: String {
        switch self {
        case .ingredients: "食材"
        case .preparations: "處理"
        case .methods: "烹飪"
        }
    }
    var seedShelves: [Shelf] {
        switch self {
        case .ingredients: Catalog.ingredients
        case .preparations: Catalog.preparations
        case .methods: Catalog.methods
        }
    }
}

enum Catalog {
    static func items(_ names: String) -> [Entry] {
        names.split(separator: "、").map { Entry(String($0)) }
    }
    static let ingredients: [Shelf] = [
        Shelf("蔬菜與香草", [
            Entry("大白菜", items("山東白菜、包心白菜（圓形）"))
        ] + items("小白菜、高麗菜、茼蒿、生菜、紅蘿蔔、白蘿蔔、馬鈴薯、蓮藕、洋蔥、青蔥、蒜頭、薑、韭菜、香菜、九層塔、番茄、玉米、豆芽菜")),
        Shelf("菇類", [
            Entry("鮮菇", items("金針菇、鮮香菇、杏鮑菇、洋菇、秀珍菇、鴻喜菇、鮮黑木耳")), Entry("乾香菇")
        ]),
        Shelf("肉類", [
            Entry("豬肉", items("豬腱肉、豬梅花肉、豬前腿肉、三層肉")),
            Entry("雞肉", [Entry("雞腿肉", [Entry("無骨雞腿")])]), Entry("肉片")
        ]),
        Shelf("水產", items("魚片、無刺魚片、鯛魚、鱸魚、魚骨、魚皮、蚵、蛤蜊、干貝、帶殼蝦、蝦仁")),
        Shelf("蛋與豆製品", items("雞蛋、茶葉蛋、豆腐、豆皮、豆乾、黃豆乾、豆絲")),
        Shelf("主食與餅皮", items("潤餅皮、冬粉")),
        Shelf("現成食品", items("魚丸、魚餃、台式餛飩、綜合火鍋料、熟冬粉、炒米粉、油雞腿、炸雞捲、紅糟肉、鮪魚罐頭、酸菜、酸白菜湯底包、菜脯、泡菜、番茄罐頭、酸梅")),
        Shelf("乾貨", items("昆布、乾干貝、小魚乾、柴魚、蝦米、海苔、花生粉、花生糖粉、海苔粉")),
        Shelf("調味料", [Entry("鹽"), Entry("糖", [Entry("糖粉")])] + items("醬油、醬油膏、甜醬、美乃滋、番茄糊、瓶裝番茄醬、哇沙比、黑醋、白胡椒、月桂葉、乾百里香、迷迭香、乾羅勒、乾奧勒岡")),
        Shelf("油、酒與高湯", items("食用油、紅酒、料理用酒、啤酒、水、無鹽高湯"))
    ]
    static let preparations = [
        Shelf("切分", items("切片、切塊、切絲、切丁、切碎、剁塊、去骨")),
        Shelf("備料", items("沖洗、瀝乾、打碎、冷藏、冷凍"))
    ]
    static let methods = [
        Shelf("加熱", items("煮、燉、炒、煎、蒸、烤、燙、滷、煨、涮、熬湯、隔水加熱、炸、氣炸、焗烤、炙烤、燻、微波")),
        Shelf("不加熱", items("拌、包捲、醃、發酵、浸泡"))
    ]
    static let aliases = [
        "大白菜": ["結球白菜"], "山東白菜": ["山東大白菜"], "高麗菜": ["甘藍"],
        "紅蘿蔔": ["胡蘿蔔"], "香菜": ["芫荽"], "三層肉": ["五花肉"],
        "無骨雞腿": ["去骨雞腿"], "洋菇": ["白蘑菇"], "燙": ["汆燙", "川燙"]
    ]
}

struct Term: Hashable, Identifiable, Codable {
    let kind: Kind
    let name: String
    var id: String { "\(kind.rawValue):\(name)" }
    init(_ kind: Kind, _ name: String) {
        self.kind = kind
        self.name = name
    }
}

enum StepReference: Codable, Hashable {
    case knowledge(Term)
    case output(UUID)

    var isAction: Bool {
        if case .knowledge(let term) = self { return term.kind != .ingredients }
        return false
    }
}

struct StepOutputLabel: Codable, Equatable {
    let number: Int
    let name: String

    var text: String {
        name.isEmpty ? "步驟 \(number) 的結果" : "步驟 \(number)　\(name)"
    }
}

struct StepItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var reference: StepReference
    var fallbackName: String
    var amount = "" // Keep the saved key used by earlier builds.
    var note: String {
        get { amount }
        set { amount = newValue }
    }
    var deletedOutput: StepOutputLabel? = nil
}

struct RecipeStep: Codable, Identifiable, Equatable {
    var id = UUID()
    var outputName = ""
    var items: [StepItem] = []
    var photoID: UUID? = nil
    var inputs: [StepItem] { items.filter { !$0.reference.isAction } }
    var actions: [StepItem] { items.filter { $0.reference.isAction } }
}

struct Recipe: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var category = ""
    var steps = [RecipeStep()]
    var introduction: String? = nil
    var note = ""
    var photoID: UUID? = nil
    var name: String { title.isEmpty ? "未命名食譜" : title }
    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedCategory: String { category.trimmingCharacters(in: .whitespacesAndNewlines) }
    var ingredients: [StepItem] {
        steps.flatMap(\.inputs).filter { if case .knowledge = $0.reference { return true }; return false }
    }
    var saveBlockMessage: String? {
        var fields: [String] = []
        if trimmedTitle.isEmpty { fields.append("食譜名稱") }
        if trimmedCategory.isEmpty { fields.append("分類") }

        var reasons: [String] = []
        if !fields.isEmpty { reasons.append("尚未填寫" + fields.joined(separator: "和") + "。") }
        if ingredients.isEmpty { reasons.append("尚未加入食材。") }
        return reasons.isEmpty ? nil : reasons.joined()
    }
    var canSave: Bool { saveBlockMessage == nil }
    var summaryAction: StepItem? {
        steps.reversed().compactMap { $0.actions.last }.first
    }
    func contains(_ term: Term) -> Bool {
        steps.contains { $0.items.contains { $0.reference == .knowledge(term) } }
    }
    func outputLabel(_ id: UUID) -> StepOutputLabel? {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return nil }
        return StepOutputLabel(number: index + 1,
                               name: steps[index].outputName.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    func outputName(_ id: UUID) -> String? { outputLabel(id)?.text }

    private func legacyOutputNumber(_ fallback: String) -> Int? {
        let prefix = "步驟 ", suffix = " 的結果"
        guard fallback.hasPrefix(prefix), fallback.hasSuffix(suffix) else { return nil }
        return Int(fallback.dropFirst(prefix.count).dropLast(suffix.count))
    }

    func displayedItems(for step: RecipeStep) -> [StepItem] {
        var results: [(index: Int, number: Int, item: StepItem)] = []
        var foods: [StepItem] = []
        for (index, item) in step.inputs.enumerated() {
            if case .output(let id) = item.reference {
                let number = outputLabel(id)?.number ?? item.deletedOutput?.number
                    ?? legacyOutputNumber(item.fallbackName) ?? Int.max
                results.append((index, number, item))
            } else {
                foods.append(item)
            }
        }
        return results.sorted {
            $0.number == $1.number ? $0.index < $1.index : $0.number < $1.number
        }.map(\.item) + foods + step.actions
    }

    func markdown(label: (StepItem) -> String) -> String {
        func clean(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func inline(_ value: String) -> String {
            value.split(whereSeparator: \.isNewline).map { clean(String($0)) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }

        var paragraphs = ["# " + inline(name)]
        let intro = clean(introduction ?? "")
        if !intro.isEmpty { paragraphs.append(intro) }
        for (index, step) in steps.enumerated() {
            let output = inline(step.outputName)
            var paragraph = "## 步驟\(index + 1)" + (output.isEmpty ? "" : "　" + output)
            let items = displayedItems(for: step).compactMap { item -> String? in
                if case .output(let source) = item.reference {
                    if let output = outputLabel(source) ?? item.deletedOutput {
                        let name = inline(output.name)
                        return "▶ 步驟\(output.number)" + (name.isEmpty ? "" : "　" + name)
                    }
                    if let number = legacyOutputNumber(item.fallbackName) { return "▶ 步驟\(number)" }
                    let fallback = inline(label(item))
                    return fallback.isEmpty ? nil : "▶ " + fallback
                }
                let name = inline(label(item))
                guard !name.isEmpty else { return nil }
                let note = inline(item.note)
                return note.isEmpty ? name : name + "（" + note + "）"
            }
            if !items.isEmpty { paragraph += "\n" + items.joined(separator: "\n") }
            paragraphs.append(paragraph)
        }
        let note = clean(self.note)
        if !note.isEmpty { paragraphs.append(note) }
        return paragraphs.joined(separator: "\n\n")
    }

    mutating func deleteStep(_ id: UUID) {
        guard let label = outputLabel(id) else { return }
        for index in steps.indices where steps[index].id != id {
            for itemIndex in steps[index].items.indices
                where steps[index].items[itemIndex].reference == .output(id) {
                steps[index].items[itemIndex].deletedOutput = label
            }
        }
        steps.removeAll { $0.id == id }
    }
    func outputChoices(for id: UUID) -> [RecipeStep] {
        steps.filter { $0.id != id && !$0.items.isEmpty }
    }
    func invalidInputs() -> Set<UUID> {
        let sources = Dictionary(uniqueKeysWithValues: steps.map { ($0.id, $0) })
        let graph = sources.mapValues { step in
            step.inputs.compactMap { item -> UUID? in
                if case .output(let id) = item.reference { return id }
                return nil
            }
        }
        func reaches(_ start: UUID, _ target: UUID) -> Bool {
            var pending = [start]
            var seen = Set<UUID>()
            while let next = pending.popLast() {
                if next == target { return true }
                if seen.insert(next).inserted { pending.append(contentsOf: graph[next] ?? []) }
            }
            return false
        }
        return Set(steps.flatMap { step in
            step.inputs.compactMap { input -> UUID? in
                guard case .output(let source) = input.reference else { return nil }
                return sources[source]?.items.isEmpty != false || reaches(source, step.id) ? input.id : nil
            }
        })
    }
    mutating func moveItem(_ id: UUID, to stepID: UUID) {
        guard let source = steps.firstIndex(where: { $0.items.contains { $0.id == id } }),
              let target = steps.firstIndex(where: { $0.id == stepID }), source != target,
              let index = steps[source].items.firstIndex(where: { $0.id == id }) else { return }
        let item = steps[source].items.remove(at: index)
        steps[target].items.append(item)
    }

    mutating func moveStep(_ id: UUID, over destination: UUID) {
        guard let start = steps.firstIndex(where: { $0.id == id }),
              let end = steps.firstIndex(where: { $0.id == destination }), start != end else { return }
        let step = steps.remove(at: start)
        steps.insert(step, at: end)
    }

    static func example(_ title: String, _ category: String, _ foods: [String], _ methods: [String], note: String = "") -> Recipe {
        let items = foods.map { StepItem(reference: .knowledge(Term(.ingredients, $0)), fallbackName: $0) }
            + methods.map { StepItem(reference: .knowledge(Term(.methods, $0)), fallbackName: $0) }
        return Recipe(title: title, category: category, steps: [RecipeStep(items: items)], note: note)
    }
    static let testExamples: [Recipe] = [
        .example("魚鮮火鍋", "火鍋", ["大白菜", "白蘿蔔", "鮮菇", "鱸魚", "昆布"], ["煮"]),
        .example("紅酒燉菜", "燉菜", ["洋蔥", "紅蘿蔔", "馬鈴薯", "豬肉", "紅酒"], ["燉"]),
        .example("雙蘿蔔雞腿湯", "湯品", ["白蘿蔔", "紅蘿蔔", "雞腿肉"], ["煮"]),
        .example("潤餅捲", "捲食", ["潤餅皮", "高麗菜", "豆乾", "三層肉", "糖粉"], ["包捲"])
    ]
}

struct KnowledgeItem: Codable, Identifiable {
    var id: String
    var kind: String
    var shelf: String
    var parentID: String?
    var name: String
    var aliases: [String] = []
    var photoID: UUID? = nil

    static func seeds() -> [Self] {
        Kind.allCases.flatMap { kind in
            kind.seedShelves.flatMap { shelf in
                func records(_ entry: Entry, parent: String?) -> [Self] {
                    [Self(id: entry.id, kind: kind.rawValue, shelf: shelf.name, parentID: parent,
                          name: entry.name, aliases: Catalog.aliases[entry.name] ?? [])]
                    + entry.children.flatMap { records($0, parent: entry.id) }
                }
                return shelf.entries.flatMap { records($0, parent: nil) }
            }
        }
    }
}

@MainActor final class Notebook: ObservableObject {
    struct State: Codable {
        var recipes: [Recipe]
        var notes: [String: String]
        var knowledge: [KnowledgeItem]
        var categoryOrder: [String]
        var collapsed: Set<String>
        var knowledgeShelves: [String: [String]]? = nil
    }

    // The development recipe layout started over. Retain the older store and its
    // independent catalog without decoding or converting old recipe groups.
    private struct PriorCatalog: Decodable {
        var notes: [String: String]
        var knowledge: [KnowledgeItem]
        var categoryOrder: [String]
        var collapsed: Set<String>
    }
    private static let storeKey = "notebook-v2"
    private let defaults: UserDefaults
    private let mock: Bool
    let canPrunePhotos: Bool
    @Published private(set) var state: State { didSet { persist() } }
    var recipes: [Recipe] { state.recipes }
    var savedPhotoIDs: Set<UUID> {
        Set(state.recipes.compactMap(\.photoID)
            + state.recipes.flatMap { $0.steps.compactMap(\.photoID) }
            + state.knowledge.compactMap(\.photoID))
    }
    var categories: [String] {
        ordered(Self.presets + state.recipes.map(\.category).filter { !$0.isEmpty })
    }
    static let presets = ["火鍋", "快炒"]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mock = ProcessInfo.processInfo.arguments.contains("-ui-test")
        let existing: State? = mock ? nil : Self.read(defaults, Self.storeKey)
        canPrunePhotos = !mock && (existing != nil || defaults.object(forKey: Self.storeKey) == nil)
        if let existing {
            state = existing
        } else {
            let prior: PriorCatalog? = mock ? nil : Self.read(defaults, "notebook-v1")
            let seeds = KnowledgeItem.seeds()
            let knowledge = prior.map { catalog in
                catalog.knowledge + seeds.filter { $0.kind == Kind.preparations.rawValue }
            } ?? seeds
            let recipes = mock && !ProcessInfo.processInfo.arguments.contains("-ui-test-empty") ? Recipe.testExamples : []
            state = State(recipes: recipes, notes: prior?.notes ?? [:], knowledge: knowledge,
                          categoryOrder: Self.unique((prior?.categoryOrder ?? []) + Self.presets + recipes.map(\.category)),
                          collapsed: prior?.collapsed ?? [])
        }
    }

    private static func read<T: Decodable>(_ defaults: UserDefaults, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func persist() {
        if !mock, let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Self.storeKey)
        }
    }
    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>(); return values.filter { seen.insert($0).inserted }
    }

    func ordered(_ active: [String]) -> [String] {
        let wanted = Set(active)
        return Self.unique(state.categoryOrder + active).filter { wanted.contains($0) }
    }
    func isCollapsed(_ category: String) -> Bool { state.collapsed.contains(category) }
    func toggle(_ category: String) {
        if state.collapsed.contains(category) { state.collapsed.remove(category) }
        else { state.collapsed.insert(category) }
    }
    func setCollapsed(_ collapsed: Bool, categories: [String]) {
        if collapsed { state.collapsed.formUnion(categories) }
        else { state.collapsed.subtract(categories) }
    }
    func moveCategory(_ source: String, before target: String) -> Bool {
        guard source != target, !source.isEmpty, !target.isEmpty,
              state.categoryOrder.contains(source), state.categoryOrder.contains(target) else { return false }
        var order = state.categoryOrder.filter { $0 != source }
        guard let index = order.firstIndex(of: target) else { return false }
        order.insert(source, at: index)
        state.categoryOrder = order
        return true
    }
    func moveCategoryBy(_ source: String, offset: Int, visible: [String]) {
        guard !source.isEmpty, let current = visible.firstIndex(of: source),
              visible.indices.contains(current + offset), !visible[current + offset].isEmpty else { return }
        if offset < 0 { _ = moveCategory(source, before: visible[current + offset]) }
        else { _ = moveCategory(visible[current + offset], before: source) }
    }

    func put(_ recipe: Recipe) {
        guard recipe.canSave else { return }
        var next = state
        if let i = next.recipes.firstIndex(where: { $0.id == recipe.id }) { next.recipes[i] = recipe }
        else { next.recipes.insert(recipe, at: 0) }
        if !recipe.category.isEmpty, !next.categoryOrder.contains(recipe.category) { next.categoryOrder.append(recipe.category) }
        state = next
    }
    func deleteRecipe(_ id: UUID) { state.recipes.removeAll { $0.id == id } }

    func item(_ kind: Kind, _ id: String) -> KnowledgeItem? {
        state.knowledge.first { $0.kind == kind.rawValue && $0.id == id }
    }
    func name(_ kind: Kind, _ id: String) -> String { item(kind, id)?.name ?? id }
    func name(_ term: Term) -> String { name(term.kind, term.name) }
    func label(_ item: StepItem, in recipe: Recipe) -> String {
        switch item.reference {
        case .knowledge(let term): self.item(term.kind, term.name)?.name ?? item.fallbackName
        case .output(let source): recipe.outputName(source) ?? item.deletedOutput?.text ?? item.fallbackName
        }
    }

    func shelfNames(_ kind: Kind) -> [String] {
        activeShelvesInStoredOrder(kind).sorted {
            Self.namePrecedes($0, $1, lhsID: $0, rhsID: $1)
        }
    }
    func defaultShelf(_ kind: Kind) -> String? {
        activeShelvesInStoredOrder(kind).first
    }
    // Keep the existing editor default and saved metadata independent of display order.
    private func activeShelvesInStoredOrder(_ kind: Kind) -> [String] {
        let active = state.knowledge.filter { $0.kind == kind.rawValue }.map(\.shelf)
        let order = state.knowledgeShelves?[kind.rawValue] ?? kind.seedShelves.map(\.name)
        let present = Set(active)
        return Self.unique(order + active).filter(present.contains)
    }
    nonisolated static func namePrecedes(_ lhs: String, _ rhs: String, lhsID: String = "", rhsID: String = "") -> Bool {
        let order = lhs.compare(rhs, options: [.numeric, .caseInsensitive, .widthInsensitive],
                                locale: Locale(identifier: "zh-Hant-TW"))
        return order == .orderedSame ? lhsID < rhsID : order == .orderedAscending
    }
    static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
    }
    func shelfItems(_ kind: Kind, _ shelf: String) -> [KnowledgeItem] {
        state.knowledge.filter { $0.kind == kind.rawValue && $0.shelf == shelf }
    }
    func parents(_ kind: Kind, shelf: String, excluding itemID: String?) -> [KnowledgeItem] {
        let blocked = itemID.map { family(kind, $0) } ?? []
        return shelfItems(kind, shelf).filter { !blocked.contains($0.id) }.sorted {
            Self.namePrecedes($0.name, $1.name, lhsID: $0.id, rhsID: $1.id)
        }
    }
    private func family(_ kind: Kind, _ id: String) -> Set<String> {
        let records = state.knowledge.filter { $0.kind == kind.rawValue }
        var visited: Set<String> = [id]
        var work = [id]
        while let current = work.popLast() {
            for child in records where child.parentID == current {
                if visited.insert(child.id).inserted { work.append(child.id) }
            }
        }
        return visited
    }
    func renameShelf(_ kind: Kind, _ from: String, to name: String) -> String? {
        let names = activeShelvesInStoredOrder(kind)
        guard let index = names.firstIndex(of: from) else { return "次類已不存在。" }
        guard !name.isEmpty else { return "請輸入次類名稱。" }
        guard !names.contains(where: { $0 != from && Self.sameName($0, name) }) else { return "已有同名次類。" }
        guard name != from else { return nil }
        var next = state
        var updated = names
        updated[index] = name
        if next.knowledgeShelves == nil { next.knowledgeShelves = [:] }
        next.knowledgeShelves?[kind.rawValue] = updated
        for i in next.knowledge.indices where next.knowledge[i].kind == kind.rawValue && next.knowledge[i].shelf == from {
            next.knowledge[i].shelf = name
        }
        state = next
        return nil
    }
    func usedItems(_ kind: Kind, _ items: [KnowledgeItem]) -> [KnowledgeItem] {
        items.filter { !related(Term(kind, $0.id)).isEmpty }
    }
    func deleteShelf(_ kind: Kind, _ shelf: String, expectedIDs: Set<String>) -> String? {
        let items = shelfItems(kind, shelf)
        guard shelfNames(kind).contains(shelf), Set(items.map(\.id)) == expectedIDs else {
            return "次類內容已變更，請重新核對後再刪除。"
        }
        guard usedItems(kind, items).isEmpty else { return "次類中有物件仍被食譜使用，未刪除任何物件。" }
        var next = state
        if next.knowledgeShelves == nil { next.knowledgeShelves = [:] }
        next.knowledgeShelves?[kind.rawValue] = activeShelvesInStoredOrder(kind).filter { $0 != shelf }
        next.knowledge.removeAll { $0.kind == kind.rawValue && expectedIDs.contains($0.id) }
        for item in items { next.notes.removeValue(forKey: Term(kind, item.id).id) }
        state = next
        return nil
    }

    func shelves(_ kind: Kind) -> [Shelf] {
        let records = state.knowledge.filter { $0.kind == kind.rawValue }
        func tree(_ item: KnowledgeItem) -> Entry {
            Entry(item.name, records.filter { $0.parentID == item.id }.map(tree), id: item.id)
        }
        return shelfNames(kind).map { shelf in
            Shelf(shelf, records.filter { $0.shelf == shelf && $0.parentID == nil }.map(tree))
        }
    }
    func note(_ term: Term) -> String { state.notes[term.id, default: ""] }
    func related(_ term: Term) -> [Recipe] {
        recipes.filter { $0.contains(term) }.sorted {
            Self.namePrecedes($0.name, $1.name, lhsID: $0.id.uuidString, rhsID: $1.id.uuidString)
        }
    }

    private enum ParentPlan {
        case existing(String?)
        case create(String)
        case invalid(String)
    }

    private func parentPlan(for item: KnowledgeItem, kind: Kind, named input: String) -> ParentPlan {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .existing(nil) }
        let cycle = "不能選自己或自己的下層作為上層項目。"
        if Self.sameName(name, item.name) { return .invalid(cycle) }
        guard let candidate = state.knowledge.first(where: {
            $0.kind == item.kind && Self.sameName($0.name, name)
        }) else { return .create(name) }
        if family(kind, item.id).contains(candidate.id) { return .invalid(cycle) }
        if !Self.sameName(candidate.shelf, item.shelf) {
            return .invalid("「" + candidate.name + "」已在「" + candidate.shelf + "」，上層項目須在同一次類。")
        }
        return .existing(candidate.id)
    }

    func itemSaveProblem(_ item: KnowledgeItem, parentName: String? = nil) -> String? {
        guard let kind = Kind(rawValue: item.kind), !item.shelf.isEmpty,
              !item.name.isEmpty else { return "請填名稱並選擇次類。" }
        guard !state.knowledge.contains(where: {
            $0.kind == item.kind && $0.id != item.id && Self.sameName($0.name, item.name)
        }) else { return "知識庫已有同名項目。" }
        if let parentName {
            if case .invalid(let problem) = parentPlan(for: item, kind: kind, named: parentName) { return problem }
        } else if let parent = item.parentID,
           !parents(kind, shelf: item.shelf, excluding: item.id).contains(where: { $0.id == parent }) {
            return "請選同一次類的既有上層項目，不能選自己或自己的下層。"
        }
        return nil
    }

    func saveItem(_ item: KnowledgeItem, note: String, parentName: String? = nil) -> String? {
        guard let kind = Kind(rawValue: item.kind) else { return "請選擇分類。" }
        let names = activeShelvesInStoredOrder(kind)
        var item = item
        item.shelf = names.first(where: { Self.sameName($0, item.shelf) }) ?? item.shelf
        if let problem = itemSaveProblem(item, parentName: parentName) { return problem }
        var next = state
        if let parentName {
            switch parentPlan(for: item, kind: kind, named: parentName) {
            case .existing(let id):
                item.parentID = id
            case .create(let name):
                let parent = KnowledgeItem(id: UUID().uuidString, kind: item.kind, shelf: item.shelf, name: name)
                next.knowledge.append(parent)
                item.parentID = parent.id
            case .invalid(let problem):
                return problem
            }
        }
        if !names.contains(item.shelf) {
            if next.knowledgeShelves == nil { next.knowledgeShelves = [:] }
            next.knowledgeShelves?[kind.rawValue] = names + [item.shelf]
        }
        if let index = next.knowledge.firstIndex(where: { $0.kind == item.kind && $0.id == item.id }) {
            let descendants = family(kind, item.id)
            next.knowledge[index] = item
            for i in next.knowledge.indices where next.knowledge[i].kind == item.kind && descendants.contains(next.knowledge[i].id) {
                next.knowledge[i].shelf = item.shelf
            }
        } else {
            next.knowledge.append(item)
        }
        next.notes[Term(kind, item.id).id] = note.isEmpty ? nil : note
        state = next
        return nil
    }
    func deleteItem(_ kind: Kind, _ id: String, confirmedRecipes: Set<UUID> = []) -> Bool {
        let term = Term(kind, id)
        let affected = Set(related(term).map(\.id))
        guard affected == confirmedRecipes, affected.isEmpty || kind == .ingredients,
              let old = item(kind, id) else { return false }
        var next = state
        for i in next.recipes.indices where affected.contains(next.recipes[i].id) {
            for j in next.recipes[i].steps.indices {
                next.recipes[i].steps[j].items.removeAll { $0.reference == .knowledge(term) }
            }
        }
        for i in next.knowledge.indices where next.knowledge[i].kind == kind.rawValue && next.knowledge[i].parentID == id {
            next.knowledge[i].parentID = old.parentID
        }
        next.knowledge.removeAll { $0.kind == kind.rawValue && $0.id == id }
        next.notes.removeValue(forKey: term.id)
        state = next
        return true
    }
}

@main struct CookJotApp: App {
    @StateObject private var notebook: Notebook
    init() {
        let notebook = Notebook()
        if notebook.canPrunePhotos { PhotoFiles.prune(keeping: notebook.savedPhotoIDs) }
        _notebook = StateObject(wrappedValue: notebook)
    }
    var body: some Scene {
        WindowGroup { Home().environmentObject(notebook).tint(Color(red: 0.22, green: 0.40, blue: 0.30)) }
    }
}
