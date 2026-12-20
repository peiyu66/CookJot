import SwiftUI

struct HomeExitRoute {
    struct Prompt {
        let title: String
        let reason: String?
        let save: (() -> Bool)?
    }
    var checks: [() -> Prompt?] = []
    let finish: () -> Void

    func checking(_ check: @escaping () -> Prompt?) -> Self {
        Self(checks: [check] + checks, finish: finish)
    }
}

private struct HomeExitKey: EnvironmentKey {
    static let defaultValue: HomeExitRoute? = nil
}

extension EnvironmentValues {
    var homeExit: HomeExitRoute? {
        get { self[HomeExitKey.self] }
        set { self[HomeExitKey.self] = newValue }
    }
}

private struct HomeAlert: Identifiable {
    let id = UUID()
    let prompt: HomeExitRoute.Prompt
    let advance: () -> Void
    let cancel: () -> Void
}

// A standard alert dismisses before the next draft is checked. Unlike a sheet,
// it cannot swap in the next prompt while remaining on screen.
private struct HomeAlertHost: UIViewControllerRepresentable {
    let request: HomeAlert?

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        return controller
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.update(request, from: controller)
    }

    @MainActor final class Coordinator {
        private var requestedID: UUID?
        private var presentedID: UUID?

        func update(_ request: HomeAlert?, from controller: UIViewController) {
            requestedID = request?.id
            guard let request, presentedID != request.id else { return }
            Task { @MainActor [weak controller] in
                guard requestedID == request.id, presentedID != request.id,
                      var presenter = controller?.viewIfLoaded?.window?.rootViewController else { return }
                while let next = presenter.presentedViewController { presenter = next }
                let alert = UIAlertController(title: request.prompt.title, message: request.prompt.reason,
                                              preferredStyle: .alert)
                func action(_ title: String, style: UIAlertAction.Style, perform: @escaping () -> Void) {
                    alert.addAction(UIAlertAction(title: title, style: style) { [weak alert] _ in
                        Task { @MainActor in
                            // Wait for UIKit's automatic dismissal, including its transition,
                            // before presenting another alert or dismissing the parent screen.
                            while alert?.presentingViewController != nil {
                                try? await Task.sleep(for: .milliseconds(20))
                            }
                            perform()
                        }
                    })
                }
                if let save = request.prompt.save {
                    action("儲存", style: .default) {
                        request.cancel()
                        if save() { request.advance() }
                    }
                }
                action("放棄修改", style: .destructive, perform: request.advance)
                action("繼續編輯", style: .cancel, perform: request.cancel)
                presentedID = request.id
                presenter.present(alert, animated: true)
            }
        }
    }
}

private struct HomeShortcut: ViewModifier {
    let route: HomeExitRoute?
    @State private var alert: HomeAlert?
    @State private var next = 0

    func body(content: Content) -> some View {
        content
            .toolbar {
                if let route {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            next = 0
                            advance(route)
                        } label: {
                            Label("回首頁", systemImage: "house").labelStyle(.iconOnly)
                        }
                        .accessibilityIdentifier("return-home")
                    }
                }
            }
            .background { HomeAlertHost(request: alert).accessibilityHidden(true) }
    }

    private func advance(_ route: HomeExitRoute) {
        while next < route.checks.count {
            let check = route.checks[next]
            next += 1
            if let prompt = check() {
                alert = HomeAlert(prompt: prompt, advance: { advance(route) }, cancel: { alert = nil })
                return
            }
        }
        alert = nil
        route.finish()
    }
}

extension View {
    func homeShortcut(_ route: HomeExitRoute?) -> some View {
        modifier(HomeShortcut(route: route))
    }
}

struct Home: View {
    @EnvironmentObject private var notebook: Notebook
    @State private var sheet: HomeSheet?
    @State private var recipePath: [UUID] = []
    @State private var conditions: [Term] = []
    @State private var match = Match.all
    @State private var pendingDeletion: Recipe?
    @State private var text = ""
    @State private var headerFrames: [String: CGRect] = [:]
    @State private var dragPreview: String?
    @State private var draggingCategory: String?
    enum HomeSheet: String, Identifiable {
        case new, search, knowledge, about
        var id: Self { self }
    }

    var matches: [Recipe] {
        notebook.recipes.filter { recipe in
            (text.isEmpty || recipe.name.localizedStandardContains(text))
            && match.includes(recipe, conditions)
        }.sorted {
            Notebook.namePrecedes($0.name, $1.name, lhsID: $0.id.uuidString, rhsID: $1.id.uuidString)
        }
    }

    private var searching: Bool { !conditions.isEmpty || !text.isEmpty }
    private var groups: [String] {
        let active = matches.map(\.category)
        return notebook.ordered(active.filter { !$0.isEmpty }) + (active.contains("") ? [""] : [])
    }

    private var allCollapsed: Bool { !groups.isEmpty && groups.allSatisfy(notebook.isCollapsed) }

    private func heading(_ category: String) -> some View {
        let closed = !searching && notebook.isCollapsed(category)
        let name = category.isEmpty ? "未分類" : category
        return HStack {
            Button {
                withAnimation { notebook.toggle(category) }
            } label: {
                Label(name, systemImage: closed ? "chevron.right" : "chevron.down")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(searching)
            .accessibilityIdentifier("category-" + name)
            if closed && !category.isEmpty && groups.filter({ !$0.isEmpty }).count > 1 {
                Image(systemName: "line.3.horizontal").frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .opacity(draggingCategory == category ? 0.4 : 1)
                    .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                        .onChanged { value in
                            draggingCategory = category
                            dragPreview = nearestHeader(to: value.location.y, excluding: category)
                        }
                        .onEnded { value in
                            defer { draggingCategory = nil; dragPreview = nil }
                            guard abs(value.translation.height) >= 16,
                                  let target = nearestHeader(to: value.location.y, excluding: category),
                                  let sourceIndex = groups.firstIndex(of: category),
                                  let targetIndex = groups.firstIndex(of: target),
                                  (value.translation.height > 0) == (sourceIndex < targetIndex) else { return }
                            _ = withAnimation {
                                sourceIndex < targetIndex ? notebook.moveCategory(target, before: category)
                                : notebook.moveCategory(category, before: target)
                            }
                        }
                    )
                    .accessibilityLabel("拖移" + name)
                    .accessibilityIdentifier("move-" + name)
                    .accessibilityAction(named: "上移") { notebook.moveCategoryBy(category, offset: -1, visible: groups) }
                    .accessibilityAction(named: "下移") { notebook.moveCategoryBy(category, offset: 1, visible: groups) }
            }
        }
        .background(dragPreview == category ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headerFrames[category] = $0 }
        .onDisappear { headerFrames.removeValue(forKey: category) }
    }

    private func nearestHeader(to location: CGFloat, excluding source: String) -> String? {
        guard let origin = headerFrames[source] else { return nil }
        let visible = groups.filter { !$0.isEmpty && $0 != source }.compactMap { name -> (String, CGRect)? in
            headerFrames[name].map { (name, $0) }
        }
        return visible.filter { entry in
            let target = entry.1.midY
            return location > origin.midY ? target > origin.midY : target < origin.midY
        }.min { abs($0.1.midY - location) < abs($1.1.midY - location) }?.0
    }

    @ViewBuilder
    private func recipeSummary(_ recipe: Recipe) -> some View {
        let method = recipe.summaryAction.map { notebook.label($0, in: recipe) }
        let foods = recipe.ingredients.map { notebook.label($0, in: recipe) }
        if method != nil || !foods.isEmpty {
            HStack(spacing: 6) {
                if let method {
                    Text(method)
                        .listPreviewStyle()
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .accessibilityIdentifier("method-summary")
                }
                if !foods.isEmpty {
                    Text(foods.joined(separator: "、"))
                        .listPreviewStyle()
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ingredient-summary")
                }
            }
        }
    }

    var body: some View {
        NavigationStack(path: $recipePath) {
            List {
                if !conditions.isEmpty || !text.isEmpty {
                    Section {
                        Text(text +
                             (text.isEmpty || conditions.isEmpty ? "" : " · ") +
                             conditions.map { notebook.name($0) }.sorted { Notebook.namePrecedes($0, $1) }.joined(separator: match == .all ? " ＋ " : " 或 "))
                        Button("清除搜尋") { conditions = []; text = "" }
                    } header: { if !conditions.isEmpty { Text(match.rawValue) } }
                }
                if matches.isEmpty {
                    if searching {
                        ContentUnavailableView("沒有符合的食譜", systemImage: "book.closed",
                                               description: Text("請調整搜尋條件。"))
                    } else {
                        Button { sheet = .new } label: {
                            ContentUnavailableView {
                                Label("還沒有食譜", systemImage: "book.closed")
                            } description: {
                                Text("新增第一篇食譜").foregroundStyle(Color.accentColor)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("還沒有食譜，新增第一篇食譜")
                        .accessibilityIdentifier("empty-new-recipe")
                    }
                }
                ForEach(groups, id: \.self) { category in
                    Section {
                        if searching || !notebook.isCollapsed(category) {
                            ForEach(matches.filter { $0.category == category }) { recipe in
                                NavigationLink(value: recipe.id) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(recipe.name).font(.headline)
                                        recipeSummary(recipe)
                                    }.padding(.vertical, 3)
                                }
                                .accessibilityIdentifier("recipe-" + recipe.name)
                                .swipeActions(allowsFullSwipe: false) {
                                    Button("刪除", role: .destructive) { pendingDeletion = recipe }
                                }
                            }
                        }
                    } header: { heading(category) }
                }
            }
            .listSectionSpacing(0)
            .alert("刪除食譜？", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })) {
                Button("取消", role: .cancel) { pendingDeletion = nil }
                Button("刪除", role: .destructive) {
                    if let pendingDeletion { notebook.deleteRecipe(pendingDeletion.id) }
                    pendingDeletion = nil
                }
            } message: {
                Text("「\(pendingDeletion?.name ?? "")」將被刪除，食材庫不受影響。")
            }
            .navigationTitle("鍋邊記")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { sheet = .knowledge } label: { Label("知識庫", systemImage: "books.vertical") }
                        .accessibilityIdentifier("knowledge")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { sheet = .about } label: {
                        Label("關於鍋邊記", systemImage: "info.circle").labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("about-cookjot")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        withAnimation { notebook.setCollapsed(!allCollapsed, categories: groups) }
                    } label: {
                        Label(allCollapsed ? "全部展開" : "全部收合",
                              systemImage: allCollapsed ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                    }
                    .disabled(searching || groups.isEmpty)
                    .accessibilityIdentifier("category-toggle-all")
                    Button { sheet = .search } label: { Label("搜尋", systemImage: "magnifyingglass") }
                        .accessibilityIdentifier("recipe-search")
                    Button { sheet = .new } label: { Label("新增食譜", systemImage: "plus") }
                        .accessibilityIdentifier("recipe-new")
                }
            }
            .navigationDestination(for: UUID.self) { recipeID in
                RecipePage(recipeID: recipeID)
                    .environment(\.homeExit, HomeExitRoute(finish: { recipePath = [] }))
            }
            .sheet(item: $sheet) { item in
                switch item {
                case .new:
                    NavigationStack { RecipeEditor(recipe: Recipe(), isNew: true) }
                        .environment(\.homeExit, HomeExitRoute(finish: { sheet = nil }))
                case .search: RecipeSearch(conditions: $conditions, match: $match, text: $text)
                case .knowledge:
                    NavigationStack { Knowledge() }
                        .environment(\.homeExit, HomeExitRoute(finish: { sheet = nil }))
                case .about:
                    CookJotAbout()
                }
            }
        }
    }
}

private struct CookJotAbout: View {
    @Environment(\.dismiss) private var dismiss

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        switch (version, build) {
        case let (version?, build?): return "版本 \(version)（建置 \(build)）"
        case let (version?, nil): return "版本 \(version)"
        case let (nil, build?): return "建置 \(build)"
        case (nil, nil): return "版本資訊未提供"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        Image("AboutIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                        Text("鍋邊記").font(.title2.bold())
                        Text(versionText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("about-version")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                Section {
                    websiteLink("隱私權政策", symbol: "hand.raised", page: "privacy", id: "about-privacy")
                    websiteLink("使用說明", symbol: "book", page: "guide", id: "about-guide")
                }
            }
            .navigationTitle("關於鍋邊記")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("about-close")
                }
            }
        }
    }

    @ViewBuilder
    private func websiteLink(_ title: String, symbol: String, page: String, id: String) -> some View {
        if let url = URL(string: "https://peiyu66.github.io/CookJot/\(page)/") {
            Link(destination: url) {
                HStack {
                    Label(title, systemImage: symbol)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityIdentifier(id)
        }
    }
}

enum Match: String, CaseIterable {
    case all = "全部符合"
    case any = "任一符合"
    func includes(_ recipe: Recipe, _ conditions: [Term]) -> Bool {
        conditions.isEmpty || (self == .all
            ? conditions.allSatisfy(recipe.contains)
            : conditions.contains(where: recipe.contains))
    }
}

struct RecipeSearch: View {
    @EnvironmentObject private var notebook: Notebook
    @Environment(\.dismiss) private var dismiss
    @Binding var conditions: [Term]
    @Binding var match: Match
    @Binding var text: String
    @State private var draft: [Term] = []
    @State private var mode = Match.all
    @State private var title = ""
    @State private var pick: Kind?
    @StateObject private var input = FieldInputSession()

    var body: some View {
        NavigationStack {
            Form {
                Section("食譜名稱") {
                    TextField("名稱含有", text: $title)
                        .managedTextInput($title, session: input)
                }
                Section("搜尋條件") {
                    Picker("比對方式", selection: $mode) {
                        ForEach(Match.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    ForEach(draft.sorted {
                        Notebook.namePrecedes(notebook.name($0), notebook.name($1), lhsID: $0.id, rhsID: $1.id)
                    }) { term in
                        HStack {
                            Text(notebook.name(term))
                            Spacer()
                            Button(role: .destructive) { draft.removeAll { $0 == term } } label: {
                                Image(systemName: "xmark.circle")
                            }.accessibilityLabel("移除\(notebook.name(term))")
                        }
                    }
                    Button("選食材") { input.finish(); pick = .ingredients }.accessibilityIdentifier("filter-ingredients")
                    Button("選處理") { input.finish(); pick = .preparations }
                    Button("選烹飪") { input.finish(); pick = .methods }
                }
            }
            .inputActions(input)
            .navigationTitle("搜尋食譜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("顯示結果") {
                        conditions = draft; match = mode; text = title
                        dismiss()
                    }.accessibilityIdentifier("filter-apply")
                }
            }
            .onAppear { draft = conditions; mode = match; title = text }
            .sheet(isPresented: Binding(get: { pick != nil }, set: { if !$0 { pick = nil } })) {
                if let pick {
                    ChooseEntries(kind: pick, selected: draft.filter { $0.kind == pick }.map(\.name)) { values in
                        draft.removeAll { $0.kind == pick }
                        draft += values.map { Term(pick, $0) }
                    }
                }
            }
        }
    }
}

struct RecipePage: View {
    @EnvironmentObject private var notebook: Notebook
    let recipeID: UUID
    var showHome = false
    var suppliedHomeExit: HomeExitRoute? = nil

    var body: some View {
        if let recipe = notebook.recipes.first(where: { $0.id == recipeID }) {
            RecipeEditor(recipe: recipe, isNew: false, showHome: showHome, suppliedHomeExit: suppliedHomeExit)
        }
    }
}

enum RecipePalette {
    static let paper = Color(uiColor: .systemBackground)
    static let stepHeader = Color(uiColor: .secondarySystemBackground)
    static let fieldLabel = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.74, alpha: 1) : UIColor(white: 0.28, alpha: 1)
    })
    static let mutedRed = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.87, green: 0.59, blue: 0.58, alpha: 1)
            : UIColor(red: 0.56, green: 0.23, blue: 0.24, alpha: 1)
    })
    static let mutedWarning = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.84, green: 0.69, blue: 0.45, alpha: 1)
            : UIColor(red: 0.55, green: 0.38, blue: 0.16, alpha: 1)
    })
}

private extension View {
    @ViewBuilder func withoutRecipeTopFade() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}

struct RecipeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.homeExit) private var homeExit
    @EnvironmentObject private var notebook: Notebook
    private let original: Recipe
    private let isNew: Bool
    private let showHome: Bool
    private let suppliedHomeExit: HomeExitRoute?
    @State private var recipe: Recipe
    @State private var leavePrompt = false
    @State private var deletePrompt = false
    @State private var collapsed: Set<UUID> = []
    @State private var frames: [UUID: CGRect] = [:]
    @State private var dropTarget: UUID?
    @State private var picking: UUID?
    @State private var editingItem: UUID?
    @State private var scrollToStep: UUID?
    @ScaledMetric(relativeTo: .body) private var emptyStepHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var noteGap: CGFloat = 20
    @State private var homeSaved: Recipe?
    @State private var usedTemplate = false
    @StateObject private var input = FieldInputSession()
    @StateObject private var photos = PhotoFlow()

    init(recipe: Recipe, isNew: Bool, showHome: Bool = false, suppliedHomeExit: HomeExitRoute? = nil) {
        original = recipe
        self.isNew = isNew
        self.showHome = showHome
        self.suppliedHomeExit = suppliedHomeExit
        _recipe = State(initialValue: recipe)
    }

    private var dirty: Bool { recipe != original }

    private func leave() {
        guard !photos.working else { return }
        if dirty { leavePrompt = true }
        else { dismiss() }
    }

    private func save() {
        guard recipe.canSave else { return }
        recipe.title = recipe.trimmedTitle
        recipe.category = recipe.trimmedCategory
        notebook.put(recipe)
        dismiss()
    }

    private func exitRoute(step: UUID? = nil, pending: @escaping () -> [StepItem] = { [] }) -> HomeExitRoute? {
        (suppliedHomeExit ?? homeExit)?.checking {
            input.finish()
            var candidate = recipe
            if let step, let index = candidate.steps.firstIndex(where: { $0.id == step }) {
                candidate.steps[index].items.append(contentsOf: pending())
            }
            guard candidate != (homeSaved ?? original) else { return nil }
            let reason = candidate.saveBlockMessage
            let save: (() -> Bool)? = reason == nil ? {
                candidate.title = candidate.trimmedTitle
                candidate.category = candidate.trimmedCategory
                notebook.put(candidate)
                homeSaved = candidate
                return true
            } : nil
            return .init(title: reason == nil ? "要儲存食譜的修改嗎？" : "食譜還不能儲存",
                         reason: reason, save: save)
        }
    }

    private func offerTemplate(for title: String) {
        guard isNew, !usedTemplate, !leavePrompt, title == recipe.title,
              let template = RecipeTemplates.matching(title),
              let draft = template.fill(recipe, ifUneditedFrom: original, lookup: notebook.item) else { return }
        usedTemplate = true
        recipe = draft
    }

    private var basics: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                fieldHeading("食譜名稱", missing: recipe.trimmedTitle.isEmpty)
                ExampleInputField(title: "食譜名稱", text: $recipe.title, example: Text("（必填）紅酒燉菜").font(.body),
                                  session: input, onCommit: offerTemplate(for:))
                    .font(recipe.title.isEmpty ? .body : .title3)
                    .foregroundStyle(Color.primary)
                    .accessibilityIdentifier("recipe-title")
            }
            ClassificationField(title: "分類", missing: recipe.trimmedCategory.isEmpty) {
                HStack(spacing: 4) {
                    ExampleInputField(title: "分類", text: $recipe.category, example: Text("（必填）燉菜"), session: input)
                        .foregroundStyle(Color.primary)
                        .accessibilityIdentifier("recipe-category-text")
                    Menu {
                        ForEach(notebook.categories, id: \.self) { value in
                            Button {
                                input.finish()
                                recipe.category = value
                            } label: {
                                if recipe.trimmedCategory == value { Label(value, systemImage: "checkmark") }
                                else { Text(value) }
                            }
                            .accessibilityIdentifier("pick-category-" + value)
                        }
                    } label: {
                        Image(systemName: "chevron.down").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("選擇分類")
                    .accessibilityIdentifier("recipe-category")
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private var introduction: Binding<String> {
        Binding(get: { recipe.introduction ?? "" }, set: { recipe.introduction = $0.isEmpty ? nil : $0 })
    }

    private func fieldHeading(_ title: String, missing: Bool = false) -> some View {
        Text(title).font(.subheadline)
            .foregroundStyle(missing ? RecipePalette.mutedRed : RecipePalette.fieldLabel)
    }

    @ViewBuilder
    private func noteField(_ title: String, prompt: String, text: Binding<String>, identifier: String) -> some View {
        Text(title).font(.body.weight(.semibold)).foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .listRowBackground(RecipePalette.stepHeader)
            .listRowSeparator(.hidden)
        ExampleInputField(title: title, text: text, example: Text(prompt), session: input, axis: .vertical)
            .lineLimit(2...8)
            .foregroundStyle(Color.primary)
            .accessibilityIdentifier(identifier)
            .padding(.vertical, 4)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5)
            }
            .listRowBackground(RecipePalette.paper)
            .listRowSeparator(.hidden)
    }

    var body: some View {
        let invalid = recipe.invalidInputs()
        return ScrollViewReader { scroll in
            List {
                basics
                Section {
                    noteField("前言", prompt: "適合天冷時吃的家常燉菜", text: introduction, identifier: "recipe-introduction")
                }
                Section {
                    if recipe.ingredients.isEmpty {
                        Text("至少加入一項食材才能儲存。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach($recipe.steps) { $step in
                        if let index = recipe.steps.firstIndex(where: { $0.id == step.id }) {
                            let empty = step.items.isEmpty && step.photoID == nil && !collapsed.contains(step.id)
                            stepHeader(step, outputName: $step.outputName, index: index)
                                .padding(.bottom, empty ? emptyStepHeight : 0)
                                .listRowBackground(
                                    VStack(spacing: 0) {
                                        RecipePalette.stepHeader
                                        if empty { RecipePalette.paper.frame(height: emptyStepHeight) }
                                    }
                                )
                                .listRowSeparator(empty ? .hidden : .automatic)
                                .id(step.id)
                            if !collapsed.contains(step.id) {
                                ForEach(recipe.displayedItems(for: step)) { item in
                                    itemRow(item, in: $step, invalid: invalid.contains(item.id))
                                }
                                if let id = step.photoID {
                                    PhotoPreview(flow: photos, id: id, entry: "step-photo-\(index + 1)") {
                                        step.photoID = nil
                                    }
                                    .listRowSeparator(.hidden)
                                }
                            }
                        }
                    }
                    addStepRow
                    noteField("筆記", prompt: "注意鹽與醬油的比例。", text: $recipe.note, identifier: "recipe-note")
                    if let id = recipe.photoID {
                        PhotoPreview(flow: photos, id: id, entry: "recipe-photo") { recipe.photoID = nil }
                            .listRowSeparator(.hidden)
                    }
                    if !isNew { recipeActions }
                }
            }
            .onChange(of: scrollToStep) { _, target in
                guard let target else { return }
                Task { @MainActor in
                    await Task.yield()
                    withAnimation { scroll.scrollTo(target, anchor: .center) }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .scrollDismissesKeyboard(.immediately).scrollBounceBehavior(.always, axes: .vertical)
            .withoutRecipeTopFade()
            .overlay(alignment: .top) {
                // Fill the scroll view's small top inset below the navigation bar.
                RecipePalette.paper.frame(height: 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .photoPresentations(photos)
        .inputActions(input)
        .toolbarBackground(RecipePalette.paper, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationTitle(isNew ? "新增食譜" : original.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!isNew)
        .interactiveDismissDisabled(dirty || photos.working)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: leave) {
                    if isNew { Text("取消") }
                    else { Label("返回", systemImage: "chevron.left") }
                }
                .accessibilityIdentifier("recipe-back")
            }
            if isNew || dirty {
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存", action: save).disabled(!recipe.canSave || photos.working)
                        .accessibilityIdentifier("recipe-save")
                }
            }
        }
        .alert(recipe.canSave ? "要儲存食譜的修改嗎？" : "食譜還不能儲存", isPresented: $leavePrompt) {
            if recipe.canSave { Button("儲存", action: save) }
            Button("放棄修改", role: .destructive) { dismiss() }
            Button("繼續編輯", role: .cancel) {}
        } message: {
            if let reason = recipe.saveBlockMessage { Text(reason) }
        }
        .alert("刪除食譜？", isPresented: $deletePrompt) {
            Button("取消", role: .cancel) {}
            Button("刪除", role: .destructive) { notebook.deleteRecipe(original.id); dismiss() }
        } message: { Text("「\(original.name)」將被刪除，知識庫不受影響。") }
        .homeShortcut(showHome ? exitRoute() : nil)
        .navigationDestination(item: $editingItem) { id in
            StepItemEditor(recipe: $recipe, itemID: id, homeExit: exitRoute())
        }
        .sheet(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } })) {
            if let id = picking, let step = recipe.steps.first(where: { $0.id == id }) {
                StepPicker(recipe: recipe, step: step,
                           makeHomeExit: { pending in exitRoute(step: id, pending: pending) }) { items in
                    guard let i = recipe.steps.firstIndex(where: { $0.id == id }) else { return }
                    recipe.steps[i].items.append(contentsOf: items)
                }
            }
        }
    }

    private var recipeActions: some View {
        HStack(spacing: 16) {
            Spacer(minLength: 0)
            ShareLink(item: recipe.markdown { notebook.label($0, in: recipe) }) {
                Label("分享食譜", systemImage: "square.and.arrow.up")
                    .foregroundStyle(Color.accentColor)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recipe-share")
            Button(role: .destructive) { deletePrompt = true } label: {
                Label("刪除食譜", systemImage: "trash")
                    .foregroundStyle(RecipePalette.mutedRed)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recipe-delete")
        }
        .listRowSeparator(.hidden)
    }

    private var addStepRow: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            Button {
                input.finish()
                let step = RecipeStep()
                recipe.steps.append(step)
                scrollToStep = step.id
            } label: {
                Label("新增步驟", systemImage: "plus.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recipe-add-step")
            if recipe.photoID == nil {
                let draft = $recipe
                AddPhotoMenu(flow: photos, entry: "recipe-photo", title: "成品照片", before: { input.finish() }) { id in
                    if draft.wrappedValue.photoID == nil { draft.wrappedValue.photoID = id }
                }
            }
        }
        .padding(.bottom, noteGap)
        .listRowBackground(RecipePalette.stepHeader)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func itemRow(_ item: StepItem, in step: Binding<RecipeStep>, invalid: Bool) -> some View {
        let name = notebook.label(item, in: recipe)
        let remove = { step.wrappedValue.items.removeAll { $0.id == item.id } }
        Group {
            if case .output = item.reference {
                itemLabel(item, name: name, invalid: invalid)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(invalid ? "\(name)，步驟引用異常" : name)
                    .accessibilityAddTraits(.isStaticText)
            } else {
                Button {
                    input.finish()
                    editingItem = item.id
                } label: {
                    itemLabel(item, name: name, invalid: invalid)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("step-item-" + name)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: remove) {
                Label("移除", systemImage: "trash")
            }
            .tint(RecipePalette.mutedRed)
            .accessibilityIdentifier("step-swipe-remove")
        }
        .accessibilityAction(named: "從步驟移除") { remove() }
    }

    private func itemLabel(_ item: StepItem, name: String, invalid: Bool) -> some View {
        let preview = item.note.split(whereSeparator: \.isNewline).joined(separator: " ")
        return StepItemRowLayout {
            HStack {
                Label {
                    Text(name)
                } icon: {
                    Image(systemName: icon(item.reference))
                        .foregroundStyle(.secondary)
                }
                if invalid {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(RecipePalette.mutedWarning)
                        .accessibilityLabel("步驟引用異常")
                        .accessibilityIdentifier("invalid-step-input")
                }
            }
            if case .knowledge = item.reference, !preview.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(preview)
                    .listPreviewStyle()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(item.note)
                    .accessibilityIdentifier("step-item-note-preview")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func icon(_ reference: StepReference) -> String {
        switch reference {
        case .output: "arrow.turn.down.right"
        case .knowledge(let term):
            switch term.kind {
            case .ingredients: "leaf"
            case .preparations: "scissors"
            case .methods: "flame"
            }
        }
    }

    private func stepHeader(_ step: RecipeStep, outputName: Binding<String>, index: Int) -> some View {
        let closed = collapsed.contains(step.id)
        let name = "步驟 \(index + 1)"
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Button {
                withAnimation {
                    if !collapsed.insert(step.id).inserted { collapsed.remove(step.id) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: closed ? "chevron.right" : "chevron.down")
                        .accessibilityHidden(true)
                    Text(name)
                }
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.trailing, 4)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("step-collapse-\(index + 1)")

            ExampleInputField(title: "步驟結果名稱", text: outputName,
                              example: Text("給步驟\(index + 1)命名"), session: input)
                .font(.subheadline)
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("step-output-name-\(index + 1)")

            if !closed {
                Button { input.finish(); picking = step.id } label: { stepToolIcon("plus") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("加入項目")
                    .accessibilityIdentifier("step-add-item-\(index + 1)")
                if step.photoID == nil {
                    let draft = $recipe
                    let stepID = step.id
                    AddPhotoMenu(flow: photos, entry: "step-photo-\(index + 1)", before: { input.finish() }) { id in
                        if let i = draft.wrappedValue.steps.firstIndex(where: { $0.id == stepID }),
                           draft.wrappedValue.steps[i].photoID == nil {
                            draft.wrappedValue.steps[i].photoID = id
                        }
                    }
                }
            }
            if closed && recipe.steps.count > 1 {
                stepToolIcon("line.3.horizontal")
                    .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                        .onChanged { dropTarget = nearestStep(at: $0.location.y, from: step.id, delta: $0.translation.height) }
                        .onEnded { value in
                            defer { dropTarget = nil }
                            guard abs(value.translation.height) >= 16,
                                  let target = nearestStep(at: value.location.y, from: step.id, delta: value.translation.height) else { return }
                            withAnimation { recipe.moveStep(step.id, over: target) }
                        })
                    .accessibilityLabel("拖移\(name)")
                    .accessibilityIdentifier("step-move-\(index + 1)")
                    .accessibilityAction(named: "上移") { moveStep(step.id, offset: -1) }
                    .accessibilityAction(named: "下移") { moveStep(step.id, offset: 1) }
            }
            Button {
                let id = step.id
                recipe.deleteStep(id)
                collapsed.remove(id)
            } label: {
                stepToolIcon("trash")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("刪除\(name)")
            .accessibilityIdentifier("step-delete-\(index + 1)")
        }
        .background(dropTarget == step.id ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[step.id] = $0 }
        .onDisappear { frames.removeValue(forKey: step.id) }
    }

    private func stepToolIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    private func nearestStep(at y: CGFloat, from id: UUID, delta: CGFloat) -> UUID? {
        guard let source = frames[id] else { return nil }
        return frames.filter { key, value in
            key != id && (delta < 0 ? value.midY < source.midY : value.midY > source.midY)
        }.min { abs($0.value.midY - y) < abs($1.value.midY - y) }?.key
    }

    private func moveStep(_ id: UUID, offset: Int) {
        guard let i = recipe.steps.firstIndex(where: { $0.id == id }),
              recipe.steps.indices.contains(i + offset) else { return }
        withAnimation { recipe.moveStep(id, over: recipe.steps[i + offset].id) }
    }
}

extension Text {
    func listPreviewStyle() -> some View {
        font(.subheadline)
            .multilineTextAlignment(.leading)
            .lineLimit(2)
            .truncationMode(.tail)
    }
}

// The trailing preview takes up at most half the width available to this row.
struct StepItemRowLayout: Layout {
    private func widths(_ width: CGFloat, _ views: Subviews) -> (CGFloat, CGFloat) {
        guard views.count > 1 else { return (width, 0) }
        let note = min(width / 2, views[1].sizeThatFits(.unspecified).width)
        return (max(0, width - note - 8), note)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width + 8 }
        let (head, note) = widths(width, subviews)
        let height = subviews.enumerated().map { i, child in
            child.sizeThatFits(.init(width: i == 0 ? head : note, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (head, note) = widths(bounds.width, subviews)
        subviews.first?.place(at: .init(x: bounds.minX, y: bounds.midY), anchor: .leading,
                              proposal: .init(width: head, height: nil))
        if subviews.count > 1 {
            subviews[1].place(at: .init(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                              proposal: .init(width: note, height: nil))
        }
    }
}

private struct StepItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var notebook: Notebook
    @Binding var recipe: Recipe
    let itemID: UUID
    let homeExit: HomeExitRoute?
    @StateObject private var input = FieldInputSession()
    @State private var editKnowledge = false

    private var source: Int? {
        recipe.steps.firstIndex { $0.items.contains { $0.id == itemID } }
    }
    private var item: StepItem? {
        source.flatMap { recipe.steps[$0].items.first { $0.id == itemID } }
    }
    private var note: Binding<String> {
        Binding(get: { item?.note ?? "" }, set: { value in
            guard let source,
                  let index = recipe.steps[source].items.firstIndex(where: { $0.id == itemID }) else { return }
            recipe.steps[source].items[index].note = value
        })
    }
    private func reorderAction(_ actions: [StepItem], index: Int, offset: Int) {
        guard let source, actions.indices.contains(index + offset),
              let a = recipe.steps[source].items.firstIndex(where: { $0.id == itemID }),
              let b = recipe.steps[source].items.firstIndex(where: { $0.id == actions[index + offset].id }) else { return }
        recipe.steps[source].items.swapAt(a, b)
        dismiss()
    }
    private func stepName(_ step: RecipeStep, index: Int) -> String {
        let prefix = "步驟 \(index + 1)"
        let name = step.outputName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? prefix : prefix + "　" + name
    }

    var body: some View {
        if let item, let source, case .knowledge(let term) = item.reference {
            let step = recipe.steps[source]
            let actions = step.actions
            let index = actions.firstIndex { $0.id == itemID }
            Form {
                Picker("步驟", selection: Binding(get: {
                    self.source.map { recipe.steps[$0].id } ?? step.id
                }, set: { target in
                    input.finish()
                    recipe.moveItem(itemID, to: target)
                })) {
                    ForEach(Array(recipe.steps.enumerated()), id: \.element.id) { offset, candidate in
                        Text(stepName(candidate, index: offset)).tag(candidate.id)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("step-item-step")

                VStack(alignment: .leading, spacing: 4) {
                    Text("筆記").font(.subheadline).foregroundStyle(RecipePalette.fieldLabel)
                    let prompt = switch term.kind {
                    case .ingredients: "分量"
                    case .preparations: "切絲"
                    case .methods: "小火慢煮"
                    }
                    ExampleInputField(title: "筆記", text: note, example: Text(prompt), session: input, axis: .vertical)
                        .lineLimit(2...6)
                        .foregroundStyle(Color.primary)
                        .accessibilityIdentifier("step-item-note")
                }
                if notebook.item(term.kind, term.name) != nil {
                    Button("編輯知識庫物件") { input.finish(); editKnowledge = true }
                        .accessibilityIdentifier("step-item-edit-knowledge")
                }
                Section {
                    if let index, actions.count > 1 {
                        Button("動作往前") { reorderAction(actions, index: index, offset: -1) }.disabled(index == 0)
                        Button("動作往後") { reorderAction(actions, index: index, offset: 1) }.disabled(index == actions.count - 1)
                    }
                    Button("從步驟移除", role: .destructive) {
                        dismiss()
                        recipe.steps[source].items.removeAll { $0.id == itemID }
                    }
                    .foregroundStyle(RecipePalette.mutedRed)
                    .accessibilityIdentifier("step-item-remove")
                }
            }
            .inputActions(input)
            .navigationTitle(notebook.label(item, in: recipe))
            .navigationBarTitleDisplayMode(.inline)
            .homeShortcut(homeExit)
            .navigationDestination(isPresented: $editKnowledge) {
                if let original = notebook.item(term.kind, term.name) {
                    ItemEditor(kind: term.kind, existing: original, startingNote: notebook.note(term),
                               startingParent: original.parentID.map { notebook.name(term.kind, $0) } ?? "",
                               editOnly: true, suppliedHomeExit: homeExit)
                }
            }
        }
    }
}

private struct StepPicker: View {
    @Environment(\.dismiss) private var dismiss
    let recipe: Recipe
    let step: RecipeStep
    let makeHomeExit: (@escaping () -> [StepItem]) -> HomeExitRoute?
    let onPick: ([StepItem]) -> Void
    @State private var query = ""
    @State private var kind: Kind = .ingredients
    @State private var shelf: String?
    @State private var selected: [StepItem] = []
    @State private var adding = false
    @State private var revealID: String?
    @State private var created: KnowledgeItem?
    @StateObject private var input = FieldInputSession()

    private var choices: [RecipeStep] { recipe.outputChoices(for: step.id) }

    private var kindSelection: Binding<Kind> {
        Binding(get: { kind }, set: { next in
            guard next != kind else { return }
            input.finish()
            shelf = nil
            revealID = nil
            kind = next
        })
    }

    private var stepTitle: String {
        let number = (recipe.steps.firstIndex { $0.id == step.id } ?? 0) + 1
        let name = step.outputName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "步驟 \(number)" : "步驟 \(number) · \(name)"
    }

    var body: some View {
        NavigationStack {
            KindList(kind: kind, query: query, shelf: $shelf,
                     pinnedTools: AnyView(catalogTools), revealID: revealID) {
                if !choices.isEmpty {
                    Text("本篇食譜的步驟結果")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(choices) { source in
                        choice(.output(source.id), name: recipe.outputName(source.id) ?? "",
                               icon: "arrow.turn.down.right")
                            .frame(minHeight: 44)
                            .padding(.horizontal, 16)
                    }
                }
            } row: { entry in
                choice(.knowledge(Term(kind, entry.id)), name: entry.name, icon: nil)
            }
            .inputActions(input)
            .navigationTitle(stepTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: returnToRecipe) {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("回上層")
                    .accessibilityIdentifier("step-picker-back")
                }
            }
            .homeShortcut(makeHomeExit(pendingForHome))
            .sheet(isPresented: $adding, onDismiss: selectCreated) {
                ItemEditor(kind: kind, existing: nil, startingNote: "", startingShelf: shelf,
                           suppliedHomeExit: makeHomeExit(pendingForHome)) { item in
                    created = item
                }
            }
        }
        // Use one exit path so a sheet gesture cannot silently drop a selection.
        .interactiveDismissDisabled()
    }

    private var catalogTools: some View {
        VStack(spacing: 0) {
            CatalogSearchBar(query: $query, prompt: "搜尋" + kind.displayName, session: input)
            HStack(spacing: 4) {
                CatalogKindPicker(kind: kindSelection, inset: 0, bottomInset: query.isEmpty ? 0 : 8)
                Button { input.finish(); adding = true } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("新增物件")
                .accessibilityIdentifier("step-picker-new")
            }
            .padding(.horizontal, 16)
        }
    }

    private func pendingForHome() -> [StepItem] {
        guard let created, let kind = Kind(rawValue: created.kind) else { return selected }
        let reference = StepReference.knowledge(Term(kind, created.id))
        if selected.contains(where: { $0.reference == reference }) { return selected }
        return selected + [StepItem(reference: reference, fallbackName: created.name)]
    }

    private func returnToRecipe() {
        input.finish()
        if !selected.isEmpty { onPick(selected) }
        dismiss()
    }

    private func selectCreated() {
        guard let item = created else { return }
        created = nil
        guard let createdKind = Kind(rawValue: item.kind) else { return }
        kind = createdKind
        let reference = StepReference.knowledge(Term(createdKind, item.id))
        if !selected.contains(where: { $0.reference == reference }) {
            selected.append(StepItem(reference: reference, fallbackName: item.name))
        }
        query = ""
        shelf = item.shelf
        revealID = item.id
    }

    private func choice(_ reference: StepReference, name: String, icon: String?) -> some View {
        let checked = selected.contains { $0.reference == reference }
        return Button {
            input.finish()
            if let i = selected.firstIndex(where: { $0.reference == reference }) { selected.remove(at: i) }
            else { selected.append(StepItem(reference: reference, fallbackName: name)) }
        } label: {
            HStack {
                if let icon { Image(systemName: icon).foregroundStyle(.secondary) }
                Text(name).foregroundStyle(.primary)
                Spacer()
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? Color.accentColor : .secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("step-choice-" + name)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}
