import Foundation

@main struct LocalNotebookChecks {
    @MainActor static func main() throws {
        let suite = "CookJot.LocalNotebookChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mushroom = Term(.ingredients, "鮮菇")
        let prior: [String: Any] = [
            "recipes": [["groups": ["Do not decode legacy recipes"]]],
            "notes": [mushroom.id: "舊食材筆記"],
            "knowledge": try JSONSerialization.jsonObject(with: JSONEncoder().encode(KnowledgeItem.seeds().filter { $0.kind != Kind.preparations.rawValue })),
            "categoryOrder": ["快炒", "火鍋"],
            "collapsed": ["快炒"]
        ]
        let oldRecipe = Recipe.example("舊步驟版", "火鍋", ["鮮菇"], [])
        var compatible = try JSONSerialization.jsonObject(with: JSONEncoder().encode(oldRecipe)) as! [String: Any]
        compatible.removeValue(forKey: "introduction")
        let oldSteps = try JSONDecoder().decode(Recipe.self, from: JSONSerialization.data(withJSONObject: compatible))
        precondition(oldSteps == oldRecipe && oldSteps.introduction == nil)
        let old = try JSONSerialization.data(withJSONObject: prior)
        defaults.set(old, forKey: "notebook-v1")
        let notebook = Notebook(defaults: defaults)
        precondition(notebook.recipes.isEmpty && notebook.note(mushroom) == "舊食材筆記")
        precondition(notebook.categories.first == "快炒" && notebook.isCollapsed("快炒"))
        precondition(notebook.item(.preparations, "切片") != nil)

        var movedDraft = Recipe.example("換步驟測試", "快炒", ["鮮菇"], [])
        movedDraft.steps.append(RecipeStep())
        movedDraft.steps[0].items[0].note = "保留筆記"
        let originalItem = movedDraft.steps[0].items[0]
        movedDraft.moveItem(originalItem.id, to: UUID())
        precondition(movedDraft.steps[0].items == [originalItem])
        movedDraft.moveItem(originalItem.id, to: movedDraft.steps[1].id)
        precondition(movedDraft.steps[0].items.isEmpty && movedDraft.steps[1].items == [originalItem])
        movedDraft.moveItem(originalItem.id, to: movedDraft.steps[1].id)
        precondition(movedDraft.steps[1].items == [originalItem] && movedDraft.canSave)

        let template = RecipeTemplates.matching("紅酒燉菜")!
        precondition(RecipeTemplates.matching("紅酒燉菜 ") == nil)
        precondition(RecipeTemplates.matching("紅酒燉菜雞腿版") == nil)
        precondition(Set(RecipeTemplates.all.map(\.title)).count == RecipeTemplates.all.count)
        let blank = Recipe()
        var named = blank
        named.title = template.title
        let filled = template.fill(named, ifUneditedFrom: blank, lookup: notebook.item)!
        precondition(filled.id == blank.id && filled.category == "燉菜")
        precondition(filled.steps.count == 4 && filled.canSave && filled.invalidInputs().isEmpty)
        precondition(filled.steps[2].inputs.map(\.reference).prefix(2).elementsEqual(
            [StepReference.output(filled.steps[0].id), .output(filled.steps[1].id)]))
        precondition(filled.steps[3].inputs.first?.reference == .output(filled.steps[2].id))
        precondition(filled.summaryAction?.fallbackName == "燉")
        precondition(filled.outputName(filled.steps[1].id) == "步驟 2　紅酒底")
        var changed = filled
        let pouring = changed.steps[1].id
        let pork = changed.steps[0].id
        let stew = changed.steps[2].id
        changed.moveStep(pouring, over: pork)
        changed.steps[0].outputName = "改名紅酒底"
        changed.deleteStep(pouring)
        let consumer = changed.steps.first { $0.id == stew }!
        let sorted = changed.displayedItems(for: consumer)
        precondition(sorted[0].reference == .output(pork) && sorted[1].reference == .output(pouring))
        precondition(notebook.label(sorted[0], in: changed) == "步驟 1　煎香豬肉")
        precondition(notebook.label(sorted[1], in: changed) == "步驟 1　改名紅酒底")
        precondition(changed.invalidInputs() == [sorted[1].id])
        let roundTrip = try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(changed))
        precondition(roundTrip == changed && roundTrip.invalidInputs() == [sorted[1].id])

        let second = template.fill(named, ifUneditedFrom: blank, lookup: notebook.item)!
        precondition(Set(filled.steps.map(\.id)).isDisjoint(with: second.steps.map(\.id)))
        named.note = "使用者的筆記"
        precondition(template.fill(named, ifUneditedFrom: blank, lookup: notebook.item) == nil)
        precondition(notebook.recipes.isEmpty)

        let food = StepItem(reference: .knowledge(mushroom), fallbackName: "鮮菇")
        let prep = StepItem(reference: .knowledge(Term(.preparations, "瀝乾")), fallbackName: "瀝乾")
        let roll = StepItem(reference: .knowledge(Term(.methods, "包捲")), fallbackName: "包捲")
        var recipe = Recipe(title: "  測試食譜  ", category: " 捲食 ")
        recipe.steps[0].items = [food]
        recipe.introduction = "前言\n第二行"
        recipe.note = "另存筆記"
        precondition(recipe.canSave && recipe.summaryAction == nil)
        recipe.title = recipe.trimmedTitle
        recipe.category = recipe.trimmedCategory
        precondition(Recipe(title: "沒有食材", category: "捲食").saveBlockMessage == "尚未加入食材。")
        precondition(Recipe(title: " ", category: " ", steps: [.init(items: [food])]).saveBlockMessage
                     == "尚未填寫食譜名稱和分類。")
        precondition(Recipe(title: " ", category: "捲食").saveBlockMessage
                     == "尚未填寫食譜名稱。尚未加入食材。")
        precondition(recipe.saveBlockMessage == nil)

        let sourceID = recipe.steps[0].id
        let use = StepItem(reference: .output(sourceID), fallbackName: "餡料")
        let consuming = RecipeStep(items: [use, roll])
        recipe.steps[0].items.append(prep)
        recipe.steps.append(consuming)
        precondition(recipe.outputName(sourceID) == "步驟 1 的結果")
        recipe.moveStep(sourceID, over: consuming.id)
        precondition(recipe.steps.map(\.id) == [consuming.id, sourceID])
        precondition(recipe.outputName(sourceID) == "步驟 2 的結果")
        precondition(recipe.outputChoices(for: consuming.id).map(\.id) == [sourceID])
        precondition(recipe.invalidInputs().isEmpty)
        recipe.moveStep(sourceID, over: consuming.id)
        recipe.steps[0].outputName = "餡料"
        recipe.steps.append(RecipeStep(items: [StepItem(reference: .knowledge(Term(.ingredients, "糖粉")), fallbackName: "糖粉")]))
        precondition(recipe.summaryAction?.id == roll.id && recipe.ingredients.count == 2)
        precondition(recipe.contains(mushroom) && recipe.contains(Term(.preparations, "瀝乾")))

        let reverse = StepItem(reference: .output(consuming.id), fallbackName: "包好的捲")
        recipe.steps[0].items.append(reverse)
        precondition(recipe.invalidInputs() == [use.id, reverse.id] && recipe.canSave)
        notebook.put(recipe)
        var restored = Notebook(defaults: defaults).recipes.first!
        precondition(restored == recipe && restored.invalidInputs() == [use.id, reverse.id])
        restored.steps.removeAll { $0.id == sourceID }
        precondition(restored.invalidInputs() == [use.id] && restored.canSave)
        notebook.put(restored)
        precondition(Notebook(defaults: defaults).recipes.first == restored)
        precondition(defaults.data(forKey: "notebook-v1") == old)

        notebook.put(Recipe(title: "測試非法分類", category: " ", steps: [.init(items: [food])]))
        precondition(notebook.recipes.count == 1)
        var item = notebook.item(.ingredients, mushroom.name)!
        item.name = "新鮮菇類"
        precondition(notebook.saveItem(item, note: "再補一筆") == nil)
        precondition(notebook.label(food, in: recipe) == "新鮮菇類")
        notebook.put(recipe)
        let onlyIngredient = Recipe(title: "唯一食材", category: "火鍋", steps: [.init(items: [food, food]), .init(items: [food])],
                                    note: "保留筆記", photoID: UUID())
        let sameDisplayedName = StepItem(reference: .knowledge(Term(.ingredients, "糖粉")), fallbackName: food.fallbackName)
        let unaffected = Recipe(title: "不同物件", category: "火鍋", steps: [.init(items: [sameDisplayedName])])
        notebook.put(onlyIngredient)
        notebook.put(unaffected)
        precondition(!notebook.deleteItem(.ingredients, mushroom.name))
        precondition(!notebook.deleteItem(.ingredients, mushroom.name, confirmedRecipes: [onlyIngredient.id]))
        precondition(notebook.related(mushroom).count == 2)
        precondition(notebook.deleteItem(.ingredients, mushroom.name, confirmedRecipes: [recipe.id, onlyIngredient.id]))
        let afterCascade = Notebook(defaults: defaults)
        precondition(afterCascade.item(.ingredients, mushroom.name) == nil && afterCascade.note(mushroom).isEmpty)
        var expectedEmpty = onlyIngredient
        for i in expectedEmpty.steps.indices { expectedEmpty.steps[i].items = [] }
        precondition(afterCascade.recipes.first(where: { $0.id == onlyIngredient.id }) == expectedEmpty)
        precondition(afterCascade.recipes.first(where: { $0.id == unaffected.id }) == unaffected)
        precondition(afterCascade.recipes.first(where: { $0.id == recipe.id })?.contains(mushroom) == false)
        precondition(!notebook.deleteItem(.preparations, "瀝乾", confirmedRecipes: [recipe.id]))
        notebook.deleteRecipe(recipe.id)
        notebook.deleteRecipe(onlyIngredient.id)
        notebook.deleteRecipe(unaffected.id)
        precondition(Notebook(defaults: defaults).recipes.isEmpty)
        let deletedSeed = notebook.shelfItems(.ingredients, "乾貨")
        precondition(!deletedSeed.isEmpty)
        precondition(notebook.deleteShelf(.ingredients, "乾貨", expectedIDs: []) != nil)
        precondition(notebook.deleteShelf(.ingredients, "乾貨", expectedIDs: Set(deletedSeed.map(\.id))) == nil)
        precondition(!Notebook(defaults: defaults).shelfNames(.ingredients).contains("乾貨"))
        let parent = KnowledgeItem(id: "qa-parent", kind: Kind.ingredients.rawValue, shelf: "測試次類", name: "測試父項")
        let child = KnowledgeItem(id: "qa-child", kind: Kind.ingredients.rawValue, shelf: "測試次類", parentID: parent.id, name: "測試子項")
        precondition(notebook.saveItem(parent, note: "筆記") == nil)
        precondition(notebook.saveItem(child, note: "筆記") == nil)
        precondition(notebook.shelves(.ingredients).first { $0.name == parent.shelf }?.entries.first?.children.first?.id == child.id)
        var invalidParent = parent
        invalidParent.parentID = child.id
        precondition(notebook.saveItem(invalidParent, note: "") != nil)
        invalidParent.shelf = "不同次類"
        precondition(notebook.saveItem(invalidParent, note: "") != nil)
        precondition(notebook.renameShelf(.ingredients, "測試次類", to: "改名次類") == nil)
        precondition(Notebook(defaults: defaults).item(.ingredients, child.id)?.shelf == "改名次類")
        let childTerm = Term(.ingredients, child.id)
        var storedNote = StepItem(reference: .knowledge(childTerm), fallbackName: child.name, amount: "舊份量")
        precondition(storedNote.note == "舊份量")
        storedNote.note = "新筆記\n第二行"
        let updatedNote = try JSONDecoder().decode(StepItem.self, from: JSONEncoder().encode(storedNote))
        precondition(updatedNote.note == storedNote.note)
        let dependent = Recipe(title: "引用保護", category: "火鍋", steps: [.init(items: [updatedNote])])
        notebook.put(dependent)
        precondition(notebook.deleteShelf(.ingredients, "改名次類", expectedIDs: [parent.id, child.id]) != nil)
        precondition(notebook.shelfItems(.ingredients, "改名次類").count == 2)
        notebook.deleteRecipe(dependent.id)
        precondition(notebook.deleteShelf(.ingredients, "改名次類", expectedIDs: [parent.id, child.id]) == nil)
        let reloaded = Notebook(defaults: defaults)
        precondition(!reloaded.shelfNames(.ingredients).contains("改名次類") && reloaded.note(childTerm).isEmpty)
        let newChild = KnowledgeItem(id: "qa-auto-child", kind: Kind.ingredients.rawValue,
                                     shelf: "自動建立測試", name: "測試根菜")
        let other = KnowledgeItem(id: "qa-auto-other", kind: newChild.kind, shelf: newChild.shelf, name: "另一種根菜")
        precondition(notebook.itemSaveProblem(newChild, parentName: "  測試根莖  ") == nil)
        precondition(notebook.shelfItems(.ingredients, newChild.shelf).isEmpty)
        precondition(notebook.saveItem(newChild, note: "子筆記", parentName: "  測試根莖  ") == nil)
        let stored = Notebook(defaults: defaults)
        let root = stored.shelfItems(.ingredients, newChild.shelf).first { $0.name == "測試根莖" }!
        precondition(root.parentID == nil && root.aliases.isEmpty && root.photoID == nil)
        precondition(stored.note(Term(.ingredients, root.id)).isEmpty)
        precondition(stored.item(.ingredients, newChild.id)?.parentID == root.id)
        precondition(notebook.saveItem(other, note: "", parentName: root.name) == nil)
        precondition(notebook.item(.ingredients, other.id)?.parentID == root.id)
        precondition(notebook.shelfItems(.ingredients, newChild.shelf).count == 3)
        var crossShelf = other
        crossShelf.shelf = "另一次類"
        precondition(notebook.saveItem(crossShelf, note: "", parentName: root.name) != nil)
        precondition(notebook.item(.ingredients, other.id)?.shelf == newChild.shelf)
        precondition(notebook.saveItem(newChild, note: "", parentName: newChild.name) != nil)
        precondition(notebook.saveItem(root, note: "", parentName: newChild.name) != nil)
        var duplicate = other
        duplicate.name = newChild.name
        precondition(notebook.saveItem(duplicate, note: "", parentName: "不得留下的新上層") != nil)
        precondition(notebook.shelfItems(.ingredients, newChild.shelf).count == 3)
        precondition(notebook.saveItem(other, note: "", parentName: "") == nil)
        precondition(notebook.item(.ingredients, other.id)?.parentID == nil)
        var onlyInShelf = KnowledgeItem(id: "qa-shelf-only", kind: Kind.ingredients.rawValue,
                                        shelf: "只有一筆", name: "測試單筆")
        precondition(notebook.saveItem(onlyInShelf, note: "") == nil)
        onlyInShelf.shelf = "移到這裡"
        precondition(notebook.itemSaveProblem(onlyInShelf) == nil)
        precondition(notebook.shelfNames(.ingredients).contains("只有一筆"))
        precondition(notebook.saveItem(onlyInShelf, note: "") == nil)
        precondition(!notebook.shelfNames(.ingredients).contains("只有一筆"))
        precondition(!Notebook(defaults: defaults).shelves(.ingredients).contains { $0.name == "只有一筆" })
        precondition(notebook.deleteItem(.ingredients, onlyInShelf.id))
        precondition(!Notebook(defaults: defaults).shelfNames(.ingredients).contains("移到這裡"))
        precondition(Notebook.namePrecedes("項目2", "項目10"))
        // A previous build could persist empty shelf labels independently of its items.
        let legacySuite = suite + ".old-shelves"
        let legacyDefaults = UserDefaults(suiteName: legacySuite)!
        defer { legacyDefaults.removePersistentDomain(forName: legacySuite) }
        let newer = KnowledgeItem(id: "qa-bean-10", kind: Kind.ingredients.rawValue, shelf: "蛋與豆品", name: "測試豆品10")
        let older = KnowledgeItem(id: "qa-bean-2", kind: Kind.ingredients.rawValue, shelf: "蛋與豆品", name: "測試豆品2")
        let legacy = Notebook.State(recipes: [], notes: [:], knowledge: [newer, older], categoryOrder: [],
                                    collapsed: [], knowledgeShelves: ["食材": ["蛋與豆製品", "蛋與豆品"]])
        let originalData = try JSONEncoder().encode(legacy)
        legacyDefaults.set(originalData, forKey: "notebook-v2")
        let upgraded = Notebook(defaults: legacyDefaults)
        precondition(upgraded.shelfNames(.ingredients) == ["蛋與豆品"])
        precondition(upgraded.shelves(.ingredients).map(\.name) == ["蛋與豆品"])
        precondition(upgraded.parents(.ingredients, shelf: "蛋與豆品", excluding: nil).map(\.id) == [older.id, newer.id])
        precondition(legacyDefaults.data(forKey: "notebook-v2") == originalData)

        let shelf10 = KnowledgeItem(id: "qa-shelf-10", kind: Kind.ingredients.rawValue, shelf: "次類10", name: "測試10")
        let shelf2 = KnowledgeItem(id: "qa-shelf-2", kind: Kind.ingredients.rawValue, shelf: "次類2", name: "測試2")
        let veg = KnowledgeItem(id: "qa-veg", kind: Kind.ingredients.rawValue, shelf: "蔬菜", name: "測試蔬菜")
        let seafood = KnowledgeItem(id: "qa-seafood", kind: Kind.ingredients.rawValue, shelf: "水產", name: "測試水產")
        let cooking = KnowledgeItem(id: "qa-action", kind: Kind.methods.rawValue, shelf: "加熱", name: "測試烹飪")
        let unordered = Notebook.State(recipes: [], notes: [:], knowledge: [shelf10, veg, cooking, shelf2, seafood],
                                       categoryOrder: ["快炒", "火鍋"], collapsed: [],
                                       knowledgeShelves: ["食材": ["蔬菜", "次類10", "已空次類", "次類2", "水產"]])
        let unorderedData = try JSONEncoder().encode(unordered)
        legacyDefaults.set(unorderedData, forKey: "notebook-v2")
        let sortedNotebook = Notebook(defaults: legacyDefaults)
        let sortedNames = sortedNotebook.shelfNames(.ingredients)
        precondition(Set(sortedNames) == ["次類2", "次類10", "水產", "蔬菜"])
        precondition(sortedNames.firstIndex(of: "次類2")! < sortedNames.firstIndex(of: "次類10")!)
        precondition(sortedNames.firstIndex(of: "水產")! < sortedNames.firstIndex(of: "蔬菜")!)
        precondition(sortedNotebook.shelves(.ingredients).map(\.name) == sortedNames)
        precondition(sortedNotebook.shelfNames(.methods) == ["加熱"])
        precondition(sortedNotebook.defaultShelf(.ingredients) == "蔬菜")
        precondition(sortedNotebook.categories == ["快炒", "火鍋"])
        precondition(legacyDefaults.data(forKey: "notebook-v2") == unorderedData)
        precondition(sortedNotebook.renameShelf(.ingredients, "次類10", to: "次類1") == nil)
        let renamed = Notebook(defaults: legacyDefaults)
        precondition(renamed.shelfNames(.ingredients).filter { $0.hasPrefix("次類") } == ["次類1", "次類2"])
        precondition(renamed.shelfItems(.ingredients, "次類1").map(\.id) == [shelf10.id])
        print("PASS: active knowledge shelves sort by name without changing stored order or editor defaults")

        // Photo fields remain optional in data saved by earlier builds.
        let photoFreeRecipe = try JSONDecoder().decode(Recipe.self, from: Data("""
            {"id":"00000000-0000-0000-0000-000000000001","title":"Old","category":"火鍋","note":"","steps":[
            {"id":"00000000-0000-0000-0000-000000000002","outputName":"","items":[]}]}
            """.utf8))
        precondition(photoFreeRecipe.photoID == nil && photoFreeRecipe.steps[0].photoID == nil)
        let oldItem = try JSONDecoder().decode(KnowledgeItem.self, from: Data("""
            {"id":"old","kind":"ingredients","shelf":"乾貨","name":"Old","aliases":[]}
            """.utf8))
        precondition(oldItem.photoID == nil)
        let recipePhoto = UUID(), stepPhoto = UUID(), itemPhoto = UUID()
        var photographed = recipe
        photographed.photoID = recipePhoto
        photographed.steps[0].photoID = stepPhoto
        notebook.put(photographed)
        var ingredient = notebook.item(.ingredients, "大白菜")!
        ingredient.photoID = itemPhoto
        precondition(notebook.saveItem(ingredient, note: "") == nil)
        let withPhotos = Notebook(defaults: defaults)
        precondition(withPhotos.savedPhotoIDs == [recipePhoto, stepPhoto, itemPhoto])
        photographed.deleteStep(photographed.steps[0].id)
        precondition(photographed.canSave)
        withPhotos.put(photographed)
        precondition(withPhotos.savedPhotoIDs == [recipePhoto, itemPhoto])
        withPhotos.deleteRecipe(photographed.id)
        precondition(withPhotos.savedPhotoIDs == [itemPhoto])
        var export = Recipe(title: "紅酒燉菜", category: "燉菜", introduction: "家常燉菜。", note: "注意鹽與醬油的比例。")
        export.steps[0].outputName = "紅酒底"
        export.steps[0].items = [
            StepItem(reference: .knowledge(Term(.methods, "煮")), fallbackName: "煮"),
            StepItem(reference: .knowledge(Term(.ingredients, "洋蔥")), fallbackName: "洋蔥", amount: "半顆\n切絲")
        ]
        export.steps.append(.init(items: [
            StepItem(reference: .knowledge(Term(.ingredients, "紅蘿蔔")), fallbackName: "紅蘿蔔"),
            StepItem(reference: .output(export.steps[0].id), fallbackName: "舊標示")
        ]))
        export.photoID = UUID()
        export.steps[0].photoID = UUID()
        let expected = """
        # 紅酒燉菜

        家常燉菜。

        ## 步驟1　紅酒底
        洋蔥（半顆 切絲）
        煮

        ## 步驟2
        ▶ 步驟1　紅酒底
        紅蘿蔔

        注意鹽與醬油的比例。
        """
        let markdown = export.markdown { withPhotos.label($0, in: export) }
        precondition(markdown == expected, markdown)
        var notesOnly = export
        notesOnly.introduction = " \n "
        notesOnly.steps = []
        precondition(notesOnly.markdown { $0.fallbackName } == "# 紅酒燉菜\n\n注意鹽與醬油的比例。")
        var introOnly = notesOnly
        introOnly.introduction = " 第一段。\n\n第二段。 "
        introOnly.note = ""
        precondition(introOnly.markdown { $0.fallbackName } == "# 紅酒燉菜\n\n第一段。\n\n第二段。")
        var unnamed = export
        unnamed.steps[0].outputName = ""
        let unnamedText = unnamed.markdown { withPhotos.label($0, in: unnamed) }
        precondition(unnamedText.contains("\n▶ 步驟1\n紅蘿蔔"))
        var removed = export
        removed.deleteStep(removed.steps[0].id)
        let removedText = removed.markdown { withPhotos.label($0, in: removed) }
        precondition(removedText.contains("\n▶ 步驟1　紅酒底\n紅蘿蔔"))

        precondition(Recipe(title: "簡單", category: "湯品", steps: []).markdown { $0.fallbackName }
                     == "# 簡單")
        print("PASS: exact Markdown spacing, step ordering, notes, and photo exclusion")
        print("PASS: legacy decoding, three photo slots, persistence and unlinking")
        print("PASS: one-step save, stable references, forward links, cycles and missing inputs, summary, persistence, and catalog protection")
    }
}
