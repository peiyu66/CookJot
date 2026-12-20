import XCTest

final class CookJotUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-test"]
        app.launch()
    }
    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let element = button(id)
        XCTAssertTrue(element.waitForExistence(timeout: 6), id, file: file, line: line)
        if id.hasPrefix("shelf-") {
            for _ in 0..<6 {
                let target = element.frame
                let viewport = app.frame
                guard viewport.height > 0, viewport.minY < target.midY, target.midY < viewport.maxY,
                      target.midX < viewport.minX + 8 || target.midX > viewport.maxX - 8 else { break }
                let y = (target.midY - viewport.minY) / viewport.height
                let forward = target.midX > viewport.midX
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: forward ? 0.88 : 0.12, dy: y))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: forward ? 0.12 : 0.88, dy: y))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }
        element.tap()
    }
    private func scrollTo(_ element: XCUIElement, attempts: Int = 6) {
        for _ in 0..<attempts where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
    private func addStepFromList() {
        let add = button("recipe-add-step")
        scrollTo(add)
        add.tap()
    }
    private func dismissKeyboardByDragging() {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.27))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.74))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 6))
    }
    private func fillTitleAndCategory(_ title: String) {
        let input = app.textFields["recipe-title"]
        XCTAssertTrue(input.waitForExistence(timeout: 6))
        input.tap()
        input.typeText(title)
        tap("recipe-category")
        tap("pick-category-快炒")
    }
    private func addTestPhoto(at slot: String) {
        scrollTo(button(slot + "-add"))
        tap(slot + "-add")
        tap("從照片相簿匯入")
        let photo = app.descendants(matching: .any).matching(NSPredicate(
            format: "label MATCHES[c] %@", "^(Photo|照片)[,，、 ].*")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 7), app.debugDescription)
        photo.tap()
        scrollTo(button(slot + "-open"))
        XCTAssertFalse(button(slot + "-add").exists)
    }

    func testStoreScreenshots() {
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        XCTAssertTrue(button("recipe-魚鮮火鍋").waitForExistence(timeout: 8))
        capture("01-recipes")
        tap("recipe-魚鮮火鍋")
        XCTAssertTrue(app.navigationBars["魚鮮火鍋"].waitForExistence(timeout: 8))
        capture("02-recipe")
        app.launch()
        tap("knowledge")
        XCTAssertTrue(app.navigationBars["知識庫"].waitForExistence(timeout: 8))
        capture("03-knowledge")
    }

    func testAboutNextToKnowledgeShowsVersionAndLinks() {
        let knowledge = button("knowledge")
        let about = button("about-cookjot")
        XCTAssertTrue(about.waitForExistence(timeout: 6))
        XCTAssertTrue(knowledge.isHittable)
        XCTAssertTrue(about.isHittable)
        XCTAssertGreaterThanOrEqual(about.frame.minX, knowledge.frame.maxX - 1)
        XCTAssertEqual(about.frame.midY, knowledge.frame.midY, accuracy: 5)
        XCTAssertEqual(about.label, "關於鍋邊記")
        about.tap()

        let version = app.staticTexts["about-version"]
        XCTAssertTrue(version.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertNotNil(version.label.range(of: #"^版本 [0-9.]+（建置 [0-9.]+）$"#,
                                           options: .regularExpression))
        for id in ["about-privacy", "about-guide"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: id).firstMatch.isHittable)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "CookJot About"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        tap("about-close")
        tap("knowledge")
        XCTAssertTrue(app.navigationBars["知識庫"].waitForExistence(timeout: 6))
    }

    func testPhotoImportPreviewShareAndRemove() {
        tap("recipe-魚鮮火鍋")
        addTestPhoto(at: "step-photo-1")
        tap("step-photo-1-open")
        tap("photo-close")
        addTestPhoto(at: "recipe-photo")
        scrollTo(button("recipe-photo-share"))
        tap("recipe-photo-share")
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@", ["儲存影像", "儲存圖片", "Save Image"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 8), app.debugDescription)
        // Let the system sheet finish animating and expand it before selecting
        // the visible icon; the cell's accessibility center may be on its label.
        let handle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.53))
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        handle.press(forDuration: 0.1, thenDragTo: top)
        XCTAssertTrue(save.isHittable, app.debugDescription)
        save.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30)).tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowLabel = NSPredicate(format: "label MATCHES[c] %@", "^(允許.*|加入.*|好|OK|Allow.*)$")
        let systemAllow = system.alerts.buttons.matching(allowLabel).firstMatch
        let appAllow = app.alerts.buttons.matching(allowLabel).firstMatch
        for _ in 0..<7 {
            if systemAllow.exists { systemAllow.tap(); break }
            if appAllow.exists { appAllow.tap(); break }
            if !save.exists { break }
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(save.waitForNonExistence(timeout: 6), app.debugDescription)
        scrollTo(button("recipe-photo-remove"))
        tap("recipe-photo-remove")
        XCTAssertTrue(button("recipe-photo-open").waitForNonExistence(timeout: 4))
        XCTAssertTrue(button("recipe-photo-add").exists)
        for _ in 0..<6 where !button("step-photo-1-open").isHittable { app.swipeDown() }
        XCTAssertTrue(button("step-photo-1-open").isHittable)
        tap("recipe-save")
        tap("recipe-魚鮮火鍋")
        scrollTo(button("step-photo-1-remove"))
        tap("step-photo-1-remove")
        XCTAssertTrue(button("step-photo-1-open").waitForNonExistence(timeout: 4))
        tap("recipe-back")
        tap("放棄修改")
        tap("recipe-魚鮮火鍋")
        scrollTo(button("step-photo-1-open"))
    }

    func testKnowledgePhotoFollowsItemSave() {
        tap("knowledge")
        let query = app.textFields["catalog-search-field"]
        query.tap()
        query.typeText("昆布")
        tap("knowledge-昆布")
        addTestPhoto(at: "knowledge-photo")
        tap("knowledge-save")
        tap("knowledge-昆布")
        scrollTo(button("knowledge-photo-remove"))
        tap("knowledge-photo-remove")
        XCTAssertTrue(button("knowledge-photo-open").waitForNonExistence(timeout: 4))
        XCTAssertTrue(button("knowledge-photo-add").exists)
        tap("knowledge-save")
        tap("knowledge-昆布")
        scrollTo(button("knowledge-photo-add"))
    }

    func testRecipePlainTextShare() {
        tap("recipe-魚鮮火鍋")
        let photo = button("recipe-photo-add")
        scrollTo(photo)
        XCTAssertEqual(photo.label, "成品照片")
        addStepFromList()
        scrollTo(button("step-add-item-2"))
        tap("step-add-item-2")
        tap("step-choice-步驟 1 的結果")
        tap("step-picker-back")
        let delete = button("recipe-delete")
        let share = button("recipe-share")
        scrollTo(share)
        XCTAssertEqual(delete.label, "刪除食譜")
        XCTAssertEqual(share.label, "分享食譜")
        XCTAssertLessThan(share.frame.midX, delete.frame.midX)
        share.tap()
        let copy = app.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@", ["拷貝", "複製", "Copy"])).firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 8), app.debugDescription)
        if !copy.isHittable { app.swipeUp() }
        copy.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)).tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(share.exists)
        XCTAssertTrue(button("recipe-save").exists)
    }

    func testLeavingIncompleteRecipeShowsOnlyActualMissingRequirements() {
        tap("recipe-new")
        fillTitleAndCategory("QA Leave")
        tap("recipe-back")
        let incomplete = app.alerts["食譜還不能儲存"]
        XCTAssertTrue(incomplete.waitForExistence(timeout: 6))
        XCTAssertTrue(incomplete.staticTexts["尚未加入食材。"].exists)
        XCTAssertFalse(incomplete.buttons["儲存"].exists)
        XCTAssertTrue(incomplete.buttons["放棄修改"].exists)
        incomplete.buttons["繼續編輯"].tap()
        XCTAssertEqual(app.textFields["recipe-title"].value as? String, "QA Leave")
        scrollTo(button("step-add-item-1"))
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("step-picker-back")
        tap("recipe-back")
        let complete = app.alerts["要儲存食譜的修改嗎？"]
        XCTAssertTrue(complete.waitForExistence(timeout: 6))
        XCTAssertTrue(complete.buttons["儲存"].isEnabled)
        complete.buttons["放棄修改"].tap()
    }

    func testRecipeTemplateFillsOnlyAfterCommittingExactTitle() {
        tap("recipe-new")
        let title = app.textFields["recipe-title"]
        let category = app.textFields["recipe-category-text"]
        title.tap()
        title.typeText("紅酒燉菜")
        XCTAssertNotEqual(category.value as? String, "燉菜")
        XCTAssertFalse(button("recipe-save").isEnabled)
        title.typeText("\n")
        XCTAssertEqual(category.value as? String, "燉菜")
        XCTAssertTrue(button("recipe-save").isEnabled)
        XCTAssertEqual(app.textFields["step-output-name-1"].value as? String, "煎香豬肉")
        let namedStep = app.textFields["step-output-name-2"]
        scrollTo(namedStep)
        XCTAssertEqual(namedStep.value as? String, "紅酒底")
        let reference = app.descendants(matching: .any)["step-item-步驟 2　紅酒底"].firstMatch
        scrollTo(reference)
        XCTAssertTrue(reference.isHittable)
        XCTAssertLessThan(reference.frame.midY, button("step-item-紅蘿蔔").frame.midY)
        tap("recipe-back")
        XCTAssertTrue(app.alerts["要儲存食譜的修改嗎？"].exists)
        app.alerts.buttons["放棄修改"].tap()
        tap("recipe-new")
        XCTAssertFalse(button("recipe-save").isEnabled)
        XCTAssertNotEqual(app.textFields["recipe-category-text"].value as? String, "燉菜")
    }

    func testNativeKeyboardDismissKeepsTitleWithoutExtraActions() {
        tap("recipe-new")
        let title = app.textFields["recipe-title"]
        title.tap()
        title.typeText("QA Swipe")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(button("field-cancel-input").exists)
        XCTAssertFalse(button("field-done-input").exists)
        dismissKeyboardByDragging()
        XCTAssertEqual(title.value as? String, "QA Swipe")
        XCTAssertFalse(button("recipe-save").isEnabled)
    }

    func testBlankPromptsHideWhileFocusedAndReturnWhenEmpty() {
        tap("recipe-new")
        let title = app.textFields["recipe-title"]
        let titleExample = "（必填）紅酒燉菜"
        XCTAssertEqual(title.placeholderValue, titleExample)
        title.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(title.placeholderValue?.isEmpty ?? true)
        dismissKeyboardByDragging()
        XCTAssertEqual(title.placeholderValue, titleExample)

        let notes = app.textFields["recipe-note"]
        scrollTo(notes)
        let notesExample = "注意鹽與醬油的比例。"
        XCTAssertEqual(notes.placeholderValue, notesExample)
        notes.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(notes.placeholderValue?.isEmpty ?? true)
        dismissKeyboardByDragging()
        XCTAssertEqual(notes.placeholderValue, notesExample)
        scrollTo(notes)
        notes.tap()
        notes.typeText("少鹽\n醬油適量")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        dismissKeyboardByDragging()
        XCTAssertEqual(notes.value as? String, "少鹽\n醬油適量")
    }

    func testKnowledgeShelfCreateRenameAndDelete() {
        tap("knowledge")
        tap("knowledge-new")
        let name = app.textFields["knowledge-name"]
        name.tap()
        name.typeText("QAIngredient")
        let shelf = app.textFields["knowledge-shelf-text"]
        XCTAssertTrue(shelf.waitForExistence(timeout: 5))
        shelf.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        if let old = shelf.value as? String, old != shelf.placeholderValue {
            shelf.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
        }
        shelf.typeText("QAShelf")
        XCTAssertEqual(shelf.value as? String, "QAShelf")
        shelf.typeText("\n")
        tap("knowledge-save")
        tap("shelf-QAShelf")
        let header = app.textFields["knowledge-shelf-name-QAShelf"]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.tap()
        header.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "QAShelf".count))
        header.typeText("QAShelf2\n")
        let group = "QAShelf2"
        XCTAssertTrue(app.textFields["knowledge-shelf-name-" + group].waitForExistence(timeout: 6))
        tap("knowledge-shelf-delete-" + group)
        let confirmation = app.alerts.firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts["QAIngredient。"].exists)
        confirmation.buttons["取消"].tap()
        tap("knowledge-shelf-delete-" + group)
        app.alerts.firstMatch.buttons["刪除"].tap()
        XCTAssertFalse(button("shelf-" + group).exists)
    }
    func testDeleteUsedIngredientWithImpactConfirmation() {
        tap("knowledge")
        let search = app.textFields["catalog-search-field"]
        search.tap()
        search.typeText("白蘿蔔")
        tap("knowledge-白蘿蔔")
        let delete = button("刪除項目")
        scrollTo(delete)
        delete.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        let message = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "有 2 篇食譜")).firstMatch
        XCTAssertTrue(message.exists)
        XCTAssertTrue(message.label.contains("魚鮮火鍋") && message.label.contains("雙蘿蔔雞腿湯"))
        alert.buttons["取消"].tap()
        XCTAssertTrue(delete.isHittable)
        tap("knowledge-back")
        let row = button("knowledge-白蘿蔔")
        scrollTo(row)
        row.swipeLeft()
        tap("knowledge-swipe-delete")
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        XCTAssertTrue(message.exists)
        alert.buttons["刪除"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 6))
        tap("完成")
        tap("recipe-魚鮮火鍋")
        XCTAssertFalse(button("step-item-白蘿蔔").exists)
        XCTAssertTrue(button("step-item-大白菜").exists)
    }

    func testKnowledgeParentAndSwipeDeletion() {
        tap("knowledge")
        tap("shelf-乾貨")
        tap("knowledge-new")
        let name = app.textFields["knowledge-name"]
        name.tap()
        name.typeText("QADryItem")
        XCTAssertEqual(app.textFields["knowledge-shelf-text"].value as? String, "乾貨")
        tap("knowledge-parent")
        tap("knowledge-parent-pick-昆布")
        XCTAssertEqual(app.textFields["knowledge-parent-text"].value as? String, "昆布")
        tap("knowledge-save")
        XCTAssertTrue(app.navigationBars["知識庫"].waitForExistence(timeout: 5), app.debugDescription)
        let parentToggle = button("expand-昆布")
        XCTAssertTrue(parentToggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertLessThan(parentToggle.frame.midX, button("knowledge-昆布").frame.midX)
        XCTAssertEqual(parentToggle.label, "收合昆布")
        let child = button("knowledge-QADryItem")
        scrollTo(child)
        parentToggle.tap()
        XCTAssertEqual(parentToggle.label, "展開昆布")
        XCTAssertTrue(child.waitForNonExistence(timeout: 5))
        tap("shelf-全部")
        tap("shelf-乾貨")
        scrollTo(parentToggle)
        XCTAssertEqual(parentToggle.label, "展開昆布")
        parentToggle.tap()
        scrollTo(child)
        XCTAssertLessThan(parentToggle.frame.midY, child.frame.midY)
        child.swipeLeft()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("knowledge-swipe-delete")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.firstMatch.buttons["取消"].tap()
        XCTAssertTrue(child.exists)
        if !button("knowledge-swipe-delete").isHittable { child.swipeLeft() }
        tap("knowledge-swipe-delete")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.firstMatch.buttons["刪除"].tap()
        XCTAssertTrue(child.waitForNonExistence(timeout: 5))
    }

    func testEmptyRecipePromptOpensEditor() {
        app.terminate()
        app.launchArguments = ["-ui-test", "-ui-test-empty"]
        app.launch()
        tap("empty-new-recipe")
        XCTAssertTrue(app.textFields["recipe-title"].waitForExistence(timeout: 6))
    }

    func testNativeSubmitAndSearchForKelp() {
        tap("recipe-new")
        let title = app.textFields["recipe-title"]
        title.tap()
        title.typeText("Base title\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 6))
        XCTAssertEqual(title.value as? String, "Base title")
        scrollTo(button("step-add-item-1"))
        tap("step-add-item-1")
        let search = app.textFields["catalog-search-field"]
        search.tap()
        search.typeText("昆")
        XCTAssertEqual(search.value as? String, "昆")
        XCTAssertTrue(button("step-picker-back").isHittable)
        XCTAssertEqual(button("step-picker-back").label, "回上層")
        XCTAssertTrue(app.navigationBars["步驟 1"].exists)
        tap("step-choice-昆布")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "昆")
        search.tap()
        search.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "昆")
        tap("catalog-clear-search")
        tap("step-picker-back")
        XCTAssertTrue(button("step-item-昆布").waitForExistence(timeout: 6))
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("step-choice-大白菜")
        tap("step-picker-back")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(button("step-item-大白菜").exists)
        XCTAssertTrue(button("step-item-昆布").exists)
    }

    func testNewCatalogItemSelectedInPlace() {
        tap("recipe-new")
        scrollTo(button("step-add-item-1"))
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("處理")
        tap("shelf-備料")
        XCTAssertFalse(button("step-choice-切片").exists)
        tap("烹飪")
        tap("shelf-不加熱")
        XCTAssertFalse(button("step-choice-煮").exists)
        let search = app.textFields["catalog-search-field"]
        search.tap()
        search.typeText("QA new method")
        tap("step-picker-new")
        let name = app.textFields["knowledge-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        tap("取消")
        XCTAssertTrue(button("step-picker-back").isHittable)
        XCTAssertEqual(search.value as? String, "QA new method")
        tap("step-picker-new")
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        name.tap()
        name.typeText("QA new method")
        tap("knowledge-save")
        XCTAssertTrue(button("step-choice-QA new method").waitForExistence(timeout: 8))
        XCTAssertTrue(button("step-choice-QA new method").isHittable)
        XCTAssertTrue(button("step-choice-QA new method").isSelected)
        XCTAssertTrue(button("shelf-不加熱").isSelected)
        tap("step-picker-back")
        XCTAssertTrue(button("step-item-大白菜").exists)
        XCTAssertEqual(app.buttons.matching(identifier: "step-item-QA new method").count, 1)
        tap("recipe-back")
        app.alerts.buttons["放棄修改"].tap()
        tap("knowledge")
        tap("烹飪")
        let catalogSearch = app.textFields["catalog-search-field"]
        catalogSearch.tap()
        catalogSearch.typeText("QA new method")
        XCTAssertTrue(app.staticTexts["QA new method"].waitForExistence(timeout: 6))
    }

    func testIngredientOnlyRecipe() {
        tap("recipe-new")
        XCTAssertFalse(button("recipe-save").isEnabled)
        fillTitleAndCategory("QA Simple")
        tap("step-add-item-1")
        scrollTo(button("step-choice-大白菜"))
        tap("step-choice-大白菜")
        tap("step-picker-back")
        tap("recipe-save")
        XCTAssertTrue(app.staticTexts["QA Simple"].waitForExistence(timeout: 6))
    }
    func testIntersectionAndUnion() {
        tap("recipe-search")
        tap("filter-ingredients")
        tap("shelf-蔬菜與香草")
        if !button("choice-紅蘿蔔").isHittable { app.swipeUp() }
        tap("choice-紅蘿蔔")
        tap("choice-白蘿蔔")
        tap("catalog-done")
        tap("filter-apply")
        XCTAssertTrue(app.staticTexts["雙蘿蔔雞腿湯"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["紅酒燉菜"].exists)
        XCTAssertFalse(app.staticTexts["魚鮮火鍋"].exists)
        tap("recipe-search")
        tap("任一符合")
        tap("filter-apply")
        XCTAssertTrue(app.staticTexts["紅酒燉菜"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["魚鮮火鍋"].exists)
        XCTAssertFalse(app.staticTexts["潤餅捲"].exists)
    }
    func testKnowledgeMethodsAndRecipeLink() {
        tap("knowledge")
        tap("烹飪")
        let simmer = button("knowledge-燉")
        scrollTo(simmer)
        simmer.tap()
        XCTAssertTrue(app.textFields["knowledge-name"].waitForExistence(timeout: 6))
        XCTAssertFalse(button("knowledge-save").exists)
        scrollTo(app.staticTexts["用到它的食譜"])
        let recipe = button("knowledge-related-紅酒燉菜")
        scrollTo(recipe)
        recipe.tap()
        XCTAssertTrue(app.textFields["recipe-title"].waitForExistence(timeout: 6))
        tap("recipe-back")
        XCTAssertTrue(app.textFields["knowledge-name"].waitForExistence(timeout: 6))
        XCTAssertFalse(button("knowledge-save").exists)
    }

    func testRecipeEditAndDelete() {
        let row = app.staticTexts["魚鮮火鍋"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
        XCTAssertFalse(button("edit-recipe").exists)
        XCTAssertFalse(button("recipe-save").exists)
        tap("recipe-back")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        row.tap()
        let title = app.textFields["recipe-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        title.tap()
        title.typeText(" QA")
        tap("recipe-back")
        app.alerts.buttons["繼續編輯"].tap()
        XCTAssertEqual(title.value as? String, "魚鮮火鍋 QA")
        tap("recipe-back")
        app.alerts.buttons["儲存"].tap()
        XCTAssertTrue(app.navigationBars["鍋邊記"].waitForExistence(timeout: 6))
        app.staticTexts["魚鮮火鍋 QA"].tap()
        for _ in 0..<4 where !button("刪除食譜").isHittable { app.swipeUp() }
        tap("刪除食譜")
        app.alerts.buttons["刪除"].tap()
        XCTAssertTrue(app.navigationBars["鍋邊記"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["魚鮮火鍋 QA"].exists)
    }
    func testRecipeObjectEditsAndDiscard() {
        app.staticTexts["魚鮮火鍋"].firstMatch.tap()
        tap("step-item-大白菜")
        let amount = app.textFields["step-item-note"]
        XCTAssertTrue(amount.waitForExistence(timeout: 6))
        XCTAssertFalse(button("更換項目").exists)
        amount.tap()
        amount.typeText("2")
        tap("step-item-remove")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(button("step-item-大白菜").exists)
        let method = button("step-item-煮")
        scrollTo(method)
        tap("step-item-煮")
        tap("step-item-remove")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("recipe-back")
        app.alerts.buttons["放棄修改"].tap()
        app.staticTexts["魚鮮火鍋"].firstMatch.tap()
        XCTAssertTrue(button("step-item-大白菜").waitForExistence(timeout: 6))
        scrollTo(method)
        XCTAssertFalse(button("recipe-save").exists)
    }

    func testInlineStepNameAndCrossCategorySelection() {
        tap("recipe-new")
        XCTAssertEqual(app.textFields["recipe-title"].placeholderValue, "（必填）紅酒燉菜")
        XCTAssertEqual(app.textFields["recipe-category-text"].placeholderValue, "（必填）燉菜")
        fillTitleAndCategory("QA Three Kinds")
        let field = app.textFields["step-output-name-1"]
        scrollTo(field)
        XCTAssertEqual(field.placeholderValue, "給步驟1命名")
        XCTAssertEqual(button("step-collapse-1").label, "步驟 1")
        XCTAssertLessThan(abs(field.frame.midY - button("step-collapse-1").frame.midY), 10)
        XCTAssertTrue(button("step-delete-1").isHittable)
        let editor = XCTAttachment(screenshot: app.screenshot())
        editor.name = "步驟標題列"
        editor.lifetime = .keepAlways
        add(editor)
        field.tap()
        field.typeText("Soup Base")
        XCTAssertEqual(field.value as? String, "Soup Base")
        tap("step-add-item-1")
        XCTAssertFalse(button("step-choice-切片").exists)
        tap("step-choice-大白菜")
        tap("處理")
        XCTAssertFalse(button("step-choice-大白菜").exists)
        tap("step-choice-切片")
        tap("烹飪")
        tap("step-choice-煮")
        let picker = XCTAttachment(screenshot: app.screenshot())
        picker.name = "加入項目三類分段"
        picker.lifetime = .keepAlways
        add(picker)
        tap("step-picker-back")
        XCTAssertTrue(button("step-item-大白菜").exists)
        XCTAssertTrue(button("step-item-切片").exists)
        XCTAssertTrue(button("step-item-煮").exists)
        for (item, hint) in [("切片", "切絲"), ("煮", "小火慢煮")] {
            scrollTo(button("step-item-" + item))
            tap("step-item-" + item)
            let note = app.textFields["step-item-note"]
            XCTAssertTrue(note.waitForExistence(timeout: 5))
            XCTAssertEqual(note.placeholderValue, hint)
            note.tap()
            note.typeText("A longer note for this particular step item that should be abbreviated in the list.")
            app.navigationBars.buttons.firstMatch.tap()
            let row = button("step-item-" + item)
            scrollTo(row)
            let preview = row.staticTexts["step-item-note-preview"]
            XCTAssertTrue(preview.exists)
            XCTAssertLessThanOrEqual(preview.frame.width, row.frame.width / 2 + 1)
        }
        scrollTo(button("recipe-add-step"))
        addStepFromList()
        scrollTo(button("step-add-item-2"))
        tap("step-add-item-2")
        let result = button("step-choice-步驟 1　Soup Base")
        let search = app.textFields["catalog-search-field"]
        XCTAssertTrue(result.exists)
        XCTAssertLessThan(result.frame.midY, search.frame.midY)
        search.tap()
        search.typeText("昆")
        XCTAssertTrue(result.exists)
        tap("step-choice-昆布")
        tap("step-choice-步驟 1　Soup Base")
        tap("catalog-clear-search")
        tap("烹飪")
        XCTAssertTrue(result.exists)
        tap("step-picker-back")
        tap("recipe-save")
        XCTAssertTrue(app.staticTexts["QA Three Kinds"].waitForExistence(timeout: 6))
    }

    func testStepOutputSurvivesReorderAndBrokenInputCanSave() {
        tap("recipe-new")
        fillTitleAndCategory("QA Steps")
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("step-picker-back")
        let add = button("recipe-add-step")
        scrollTo(add)
        addStepFromList()
        scrollTo(button("step-add-item-2"))
        tap("step-add-item-2")
        tap("step-choice-步驟 1 的結果")
        tap("step-choice-小白菜")
        tap("step-picker-back")
        let first = button("step-collapse-1")
        for _ in 0..<6 where !first.isHittable { app.swipeDown() }
        tap("step-collapse-1")
        scrollTo(button("step-collapse-2"))
        tap("step-collapse-2")
        let handle = app.descendants(matching: .any)["step-move-1"].firstMatch
        let second = button("step-collapse-2")
        XCTAssertTrue(handle.isHittable && second.isHittable)
        handle.press(forDuration: 0.5, thenDragTo: second)
        tap("step-collapse-1")
        let linked = app.staticTexts["步驟 2 的結果"].firstMatch
        scrollTo(linked)
        XCTAssertTrue(linked.isHittable)
        linked.tap()
        XCTAssertFalse(app.textFields["step-item-note"].exists)
        XCTAssertFalse(button("更換項目").exists)
        scrollTo(button("step-collapse-2"))
        tap("step-collapse-2")
        scrollTo(button("step-delete-2"))
        tap("step-delete-2")
        XCTAssertTrue(button("recipe-save").isEnabled)
        let warning = app.descendants(matching: .any)["invalid-step-input"].firstMatch
        for _ in 0..<5 where !warning.exists { app.swipeDown() }
        XCTAssertTrue(warning.exists || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "步驟引用異常")).firstMatch.exists)
        tap("recipe-save")
        XCTAssertTrue(app.staticTexts["QA Steps"].waitForExistence(timeout: 6))
    }

    func testAddStepBeforeNotesAndInlineRemoval() {
        tap("recipe-new")
        let add = button("recipe-add-step")
        let note = app.staticTexts["筆記"].firstMatch
        XCTAssertFalse(app.navigationBars.descendants(matching: .button)["recipe-add-step"].exists)
        scrollTo(add)
        XCTAssertEqual(add.label, "新增步驟")
        XCTAssertLessThan(button("step-collapse-1").frame.midY, add.frame.midY)
        scrollTo(note)
        XCTAssertLessThan(add.frame.midY, note.frame.midY)
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("step-picker-back")
        addStepFromList()
        let newStep = button("step-collapse-2")
        scrollTo(newStep)
        XCTAssertLessThan(newStep.frame.midY, add.frame.midY)
        let empty = XCTAttachment(screenshot: app.screenshot())
        empty.name = "空步驟與新增步驟的位置"
        empty.lifetime = .keepAlways
        self.add(empty)
        tap("step-add-item-2")
        tap("step-choice-步驟 1 的結果")
        tap("step-picker-back")
        let reference = app.staticTexts["步驟 1 的結果"].firstMatch
        // An empty result-name field can also have this text as its hint.
        let referenceRow = app.descendants(matching: .any)["step-item-步驟 1 的結果"].firstMatch
        for _ in 0..<8 where !referenceRow.isHittable { app.swipeDown() }
        let target = referenceRow.isHittable ? referenceRow : reference
        XCTAssertTrue(target.isHittable)
        target.swipeLeft()
        let removal = button("step-swipe-remove").exists ? button("step-swipe-remove") : button("移除")
        XCTAssertTrue(removal.waitForExistence(timeout: 6))
        removal.tap()
        XCTAssertFalse(referenceRow.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let source = button("step-item-大白菜")
        for _ in 0..<8 where !source.isHittable { app.swipeDown() }
        XCTAssertTrue(source.isHittable, "移除引用後，來源食材仍在原步驟")
    }

    func testMoveStepItemAndEditOriginalInPlace() {
        tap("recipe-new")
        fillTitleAndCategory("QA Move")
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("step-picker-back")
        addStepFromList()
        let cabbage = button("step-item-大白菜")
        for _ in 0..<6 where !cabbage.isHittable { app.swipeDown() }
        tap("step-item-大白菜")
        let note = app.descendants(matching: .any)["step-item-note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        note.tap()
        note.typeText("KeepNote")
        let step = button("step-item-step")
        step.tap()
        tap("步驟 2")
        XCTAssertTrue(note.isHittable)
        XCTAssertEqual(note.value as? String, "KeepNote")
        XCTAssertTrue(step.label.contains("2") || (step.value as? String)?.contains("2") == true)
        tap("step-item-edit-knowledge")
        let aliases = app.textFields["knowledge-aliases"]
        XCTAssertTrue(aliases.waitForExistence(timeout: 6))
        XCTAssertFalse(button("刪除項目").exists)
        XCTAssertFalse(app.staticTexts["用到它的食譜"].exists)
        let google = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Google 圖片")).firstMatch
        let wiki = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "維基百科")).firstMatch
        scrollTo(google)
        scrollTo(wiki)
        XCTAssertFalse(button("刪除項目").exists)
        XCTAssertFalse(app.staticTexts["用到它的食譜"].exists)
        for _ in 0..<6 where !aliases.isHittable { app.swipeDown() }
        aliases.tap()
        aliases.typeText("QAName")
        tap("knowledge-save")
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        XCTAssertEqual(note.value as? String, "KeepNote")
        tap("step-item-edit-knowledge")
        XCTAssertTrue(aliases.waitForExistence(timeout: 6))
        XCTAssertTrue((aliases.value as? String)?.contains("QAName") == true)
        tap("knowledge-back")
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        let second = button("step-collapse-2")
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertGreaterThan(cabbage.frame.midY, second.frame.midY)
        XCTAssertEqual(app.buttons.matching(identifier: "step-item-大白菜").count, 1)
        tap("recipe-save")
        XCTAssertTrue(app.staticTexts["QA Move"].waitForExistence(timeout: 6))
    }

    func testHomeFromDeepEditorsChecksBothDrafts() {
        tap("recipe-new")
        fillTitleAndCategory("QA Home")
        XCTAssertFalse(button("return-home").exists)
        tap("step-add-item-1")
        tap("step-choice-大白菜")
        tap("step-picker-back")
        tap("step-item-大白菜")
        tap("step-item-edit-knowledge")
        let aliases = app.textFields["knowledge-aliases"]
        XCTAssertTrue(aliases.waitForExistence(timeout: 6))
        aliases.tap()
        aliases.typeText("QA Home Alias")
        tap("return-home")
        let item = app.staticTexts["要儲存物件的修改嗎？"]
        XCTAssertTrue(item.waitForExistence(timeout: 6))
        tap("放棄修改")
        let recipe = app.staticTexts["要儲存食譜的修改嗎？"]
        XCTAssertTrue(recipe.waitForExistence(timeout: 6))
        tap("繼續編輯")
        XCTAssertTrue(aliases.isHittable)

        tap("return-home")
        XCTAssertTrue(item.waitForExistence(timeout: 6))
        tap("放棄修改")
        XCTAssertTrue(recipe.waitForExistence(timeout: 6))
        tap("儲存")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["QA Home"].exists)
    }

    func testHomeFromDirtyKnowledgeShowsPromptAndReturnsHome() {
        let query = app.textFields["catalog-search-field"]
        let aliases = app.textFields["knowledge-aliases"]
        func openItem() {
            tap("knowledge")
            query.tap()
            query.typeText("昆布")
            tap("knowledge-昆布")
            XCTAssertTrue(aliases.waitForExistence(timeout: 6))
        }

        openItem()
        aliases.tap()
        aliases.typeText("QA Discard Alias")
        tap("return-home")
        let prompt = app.staticTexts["要儲存物件的修改嗎？"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 6))
        tap("繼續編輯")
        XCTAssertTrue(aliases.waitForExistence(timeout: 6))
        XCTAssertTrue((aliases.value as? String)?.contains("QA Discard Alias") == true)
        tap("return-home")
        XCTAssertTrue(prompt.waitForExistence(timeout: 6))
        tap("放棄修改")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))

        openItem()
        XCTAssertFalse((aliases.value as? String)?.contains("QA Discard Alias") == true)
        aliases.tap()
        aliases.typeText("QA Save Alias")
        tap("return-home")
        XCTAssertTrue(prompt.waitForExistence(timeout: 6))
        tap("儲存")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))

        openItem()
        XCTAssertTrue((aliases.value as? String)?.contains("QA Save Alias") == true)
    }

    func testHomeWhileTypingPotatoAlias() {
        tap("knowledge")
        tap("shelf-蔬菜與香草")
        scrollTo(button("knowledge-馬鈴薯"), attempts: 12)
        tap("knowledge-馬鈴薯")
        let aliases = app.textFields["knowledge-aliases"]
        XCTAssertTrue(aliases.waitForExistence(timeout: 6))
        aliases.tap()
        aliases.typeText("X")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        button("return-home").tap()
        let prompt = app.alerts["要儲存物件的修改嗎？"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 6))
        XCTAssertTrue(prompt.buttons["儲存"].isHittable)
        XCTAssertTrue(prompt.buttons["放棄修改"].isHittable)
        XCTAssertTrue(prompt.buttons["繼續編輯"].isHittable)
        tap("放棄修改")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))
    }

    func testHomeAfterRenamingKnowledgeSearchResult() {
        tap("knowledge")
        let query = app.textFields["catalog-search-field"]
        query.tap()
        query.typeText("昆布")
        tap("knowledge-昆布")
        let name = app.textFields["knowledge-name"]
        name.tap()
        let old = name.value as? String ?? ""
        XCTAssertEqual(old, "昆布")
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "QA Kelp")
        XCTAssertEqual(name.value as? String, "QA Kelp")
        tap("return-home")
        XCTAssertTrue(app.staticTexts["要儲存物件的修改嗎？"].waitForExistence(timeout: 6))
        tap("儲存")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))
        tap("knowledge")
        query.tap()
        query.typeText("QA Kelp")
        XCTAssertTrue(button("knowledge-QA Kelp").waitForExistence(timeout: 6))
    }

    func testHomeFromExistingRecipeAndKnowledge() {
        tap("recipe-魚鮮火鍋")
        XCTAssertFalse(button("return-home").exists)
        tap("step-item-大白菜")
        tap("return-home")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))
        tap("knowledge")
        XCTAssertFalse(button("return-home").exists)
        tap("烹飪")
        let query = app.textFields["catalog-search-field"]
        query.tap()
        query.typeText("燉")
        tap("knowledge-燉")
        XCTAssertTrue(button("return-home").waitForExistence(timeout: 6))
        scrollTo(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Google 搜尋")).firstMatch)
        scrollTo(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "維基百科")).firstMatch)
        tap("return-home")
        XCTAssertTrue(button("recipe-new").waitForExistence(timeout: 6))
    }

    func testStepPickerFiltersStayVisibleWhileScrolling() {
        tap("recipe-魚鮮火鍋")
        scrollTo(button("step-add-item-1"))
        tap("step-add-item-1")
        let search = app.textFields["catalog-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        tap("shelf-蔬菜與香草")
        let initialY = search.frame.midY
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.83))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.42))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(search.isHittable)
        XCTAssertEqual(search.frame.midY, initialY, accuracy: 8)
        XCTAssertTrue(button("shelf-蔬菜與香草").isHittable)
        XCTAssertTrue(button("step-picker-new").isHittable)
    }

    func testKnowledgeSubcategoriesSortByName() {
        tap("knowledge")
        let all = button("shelf-全部")
        let seafood = button("shelf-水產")
        let staples = button("shelf-主食與餅皮")
        let meat = button("shelf-肉類")
        for chip in [all, seafood, staples, meat] { XCTAssertTrue(chip.waitForExistence(timeout: 5)) }
        XCTAssertLessThan(all.frame.minX, seafood.frame.minX)
        XCTAssertLessThan(seafood.frame.minX, staples.frame.minX)
        XCTAssertLessThan(staples.frame.minX, meat.frame.minX)
        seafood.tap()
        XCTAssertTrue(seafood.isSelected)
    }

    func testKnowledgeSubcategoriesStayBelowKindWhileScrolling() {
        tap("knowledge")
        let kind = button("食材")
        let all = button("shelf-全部")
        let dried = button("shelf-乾貨")
        XCTAssertTrue(kind.exists)
        XCTAssertTrue(all.exists)
        XCTAssertLessThanOrEqual(abs(all.frame.minY - kind.frame.maxY), 10)
        let initialY = all.frame.midY
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "knowledge-")).allElementsBoundByIndex
            .first { $0.isHittable && $0.frame.midY > all.frame.maxY + 10 && $0.frame.midY < app.frame.midY }
        XCTAssertNotNil(item)
        let rowY = item?.frame.midY
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.78))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.38))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(all.isHittable)
        XCTAssertEqual(all.frame.midY, initialY, accuracy: 2)
        if let item, let rowY, item.isHittable {
            XCTAssertLessThan(item.frame.midY, rowY - 20)
        }
        tap("shelf-乾貨")
        XCTAssertTrue(dried.isSelected)
        let search = app.textFields["catalog-search-field"]
        search.tap()
        search.typeText("昆")
        XCTAssertFalse(all.exists)
        tap("catalog-clear-search")
        XCTAssertTrue(dried.waitForExistence(timeout: 5))
        XCTAssertTrue(dried.isSelected)
    }

    func testKnowledgeCreatesMissingParentOnlyWhenSaved() {
        tap("knowledge")
        let query = app.textFields["catalog-search-field"]
        query.tap()
        query.typeText("昆布")
        tap("knowledge-昆布")
        let parent = app.textFields["knowledge-parent-text"]
        XCTAssertTrue(parent.waitForExistence(timeout: 6))
        parent.tap()
        parent.typeText("QA Root")
        tap("knowledge-back")
        let changes = app.alerts["要儲存物件的修改嗎？"]
        XCTAssertTrue(changes.waitForExistence(timeout: 6))
        changes.buttons["放棄修改"].tap()
        tap("catalog-clear-search")
        query.tap()
        query.typeText("QA Root")
        XCTAssertTrue(app.staticTexts["找不到食材"].waitForExistence(timeout: 6))
        tap("catalog-clear-search")
        query.tap()
        query.typeText("昆布")
        tap("knowledge-昆布")
        parent.tap()
        parent.typeText("QA Root")
        tap("knowledge-save")
        tap("knowledge-昆布")
        XCTAssertEqual(parent.value as? String, "QA Root")
        tap("knowledge-back")
        tap("catalog-clear-search")
        query.tap()
        query.typeText("QA Root")
        tap("knowledge-QA Root")
        XCTAssertEqual(parent.placeholderValue, "留空即在根層")
    }

    func testKnowledgeCRUD() {
        tap("knowledge")
        tap("shelf-乾貨")
        tap("knowledge-new")
        let name = app.textFields["knowledge-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        let kindField = app.textFields["knowledge-kind-text"]
        let shelfField = app.textFields["knowledge-shelf-text"]
        XCTAssertTrue(kindField.exists)
        XCTAssertTrue(shelfField.exists)
        XCTAssertLessThan(kindField.frame.midX, shelfField.frame.midX)
        XCTAssertEqual(kindField.frame.midY, shelfField.frame.midY, accuracy: 2)
        name.tap()
        name.typeText("QAIngredient")
        tap("knowledge-save")

        let query = app.textFields["catalog-search-field"]
        XCTAssertTrue(query.waitForExistence(timeout: 6))
        query.tap()
        query.typeText("QAIngredient")
        let result = button("knowledge-QAIngredient")
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        result.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        let parent = app.textFields["knowledge-parent-text"]
        XCTAssertTrue(parent.exists)
        XCTAssertFalse(button("knowledge-save").exists)
        XCTAssertFalse(button("編輯").exists)
        tap("knowledge-back")
        XCTAssertFalse(app.alerts.firstMatch.exists)

        tap("knowledge-QAIngredient")
        parent.tap()
        parent.typeText("QAIngredient")
        tap("knowledge-back")
        let invalid = app.alerts["物件還不能儲存"]
        XCTAssertTrue(invalid.waitForExistence(timeout: 6))
        XCTAssertFalse(invalid.buttons["儲存"].exists)
        XCTAssertTrue(invalid.staticTexts["不能選自己或自己的下層作為上層項目。"].exists)
        invalid.buttons["放棄修改"].tap()

        tap("knowledge-QAIngredient")
        XCTAssertFalse(button("knowledge-save").exists)
        tap("knowledge-parent")
        tap("knowledge-parent-pick-昆布")
        name.tap()
        name.typeText("Two")
        XCTAssertTrue(button("knowledge-save").isEnabled)
        tap("knowledge-back")
        let changes = app.alerts["要儲存物件的修改嗎？"]
        XCTAssertTrue(changes.waitForExistence(timeout: 6))
        changes.buttons["繼續編輯"].tap()
        XCTAssertEqual(parent.value as? String, "昆布")
        tap("knowledge-back")
        XCTAssertTrue(changes.waitForExistence(timeout: 6))
        changes.buttons["儲存"].tap()

        tap("knowledge-QAIngredientTwo")
        XCTAssertTrue(app.navigationBars["QAIngredientTwo"].waitForExistence(timeout: 6))
        XCTAssertEqual(parent.value as? String, "昆布")
        XCTAssertFalse(button("knowledge-save").exists)
        scrollTo(button("刪除項目"))
        tap("刪除項目")
        tap("刪除")
        XCTAssertTrue(app.navigationBars["知識庫"].waitForExistence(timeout: 6))
        XCTAssertFalse(button("knowledge-QAIngredientTwo").exists)
    }
    func testCategoryCollapseAndEmptyPreset() {
        let moveFire = app.descendants(matching: .any)["move-火鍋"].firstMatch
        XCTAssertFalse(moveFire.exists)
        tap("category-火鍋")
        XCTAssertFalse(app.staticTexts["魚鮮火鍋"].exists)
        XCTAssertTrue(moveFire.exists)
        let toggleAll = button("category-toggle-all")
        XCTAssertEqual(toggleAll.label, "全部收合")
        tap("category-toggle-all")
        XCTAssertEqual(toggleAll.label, "全部展開")
        XCTAssertTrue(moveFire.exists)
        let soup = button("category-湯品")
        XCTAssertTrue(soup.isHittable)
        XCTAssertFalse(app.staticTexts["雙蘿蔔雞腿湯"].exists)
        let collapsed = XCTAttachment(screenshot: app.screenshot())
        collapsed.name = "全部收合"
        collapsed.lifetime = .keepAlways
        add(collapsed)
        tap("category-toggle-all")
        XCTAssertEqual(toggleAll.label, "全部收合")
        XCTAssertTrue(app.staticTexts["魚鮮火鍋"].exists)
        XCTAssertFalse(moveFire.exists)
        let method = app.staticTexts.matching(identifier: "method-summary").firstMatch
        let ingredients = app.staticTexts.matching(identifier: "ingredient-summary").firstMatch
        XCTAssertTrue(method.exists)
        XCTAssertTrue(ingredients.exists)
        XCTAssertLessThan(abs(method.frame.midY - ingredients.frame.midY), 3)
        tap("recipe-new")
        tap("recipe-category")
        tap("pick-category-快炒")
        XCTAssertEqual(app.textFields["recipe-category-text"].value as? String, "快炒")
    }

    func testDragCollapsedCategories() {
        tap("category-火鍋")
        tap("category-燉菜")
        let moving = app.descendants(matching: .any)["move-火鍋"].firstMatch
        let destination = button("category-燉菜")
        XCTAssertTrue(moving.waitForExistence(timeout: 6))
        XCTAssertLessThan(moving.frame.midY, destination.frame.midY)
        moving.press(forDuration: 0.7, thenDragTo: destination)
        let predicate = NSPredicate { _, _ in moving.frame.midY > destination.frame.midY }
        expectation(for: predicate, evaluatedWith: nil)
        waitForExpectations(timeout: 8)
    }
}
