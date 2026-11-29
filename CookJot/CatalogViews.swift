import SwiftUI

// Track the focused field so scrolling can dismiss it without submitting.
final class FieldInputSession: ObservableObject {
    private struct Active {
        var id: UUID
        var finish: (Bool) -> Void
    }
    @Published private var active: Active?
    var isEditing: Bool { active != nil }

    func begin(_ id: UUID, finish: @escaping (Bool) -> Void) {
        active = Active(id: id, finish: finish)
    }
    func end(_ id: UUID) {
        if active?.id == id { active = nil }
    }
    func finish(confirm: Bool = false) {
        guard let active else { return }
        self.active = nil
        active.finish(confirm)
    }
}

private struct FieldInputModifier: ViewModifier {
    @Binding var text: String
    let session: FieldInputSession
    let submitLabel: SubmitLabel
    let submitToFinish: Bool
    let onCommit: ((String) -> Void)?
    let onFocusChange: ((Bool) -> Void)?
    @State private var id = UUID()
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onChange(of: focused) { _, editing in
                onFocusChange?(editing)
                if editing {
                    session.begin(id) { confirm in
                        focused = false
                        if confirm { onCommit?(text) }
                    }
                } else {
                    session.end(id)
                }
            }
            .submitLabel(submitLabel)
            .onSubmit { if submitToFinish && focused { session.finish(confirm: true) } }
            .onDisappear { session.end(id) }
    }
}

extension View {
    func managedTextInput(_ text: Binding<String>, session: FieldInputSession, multiline: Bool = false,
                          key: SubmitLabel = .done, onCommit: ((String) -> Void)? = nil,
                          onFocusChange: ((Bool) -> Void)? = nil) -> some View {
        modifier(FieldInputModifier(text: text, session: session, submitLabel: multiline ? .return : key,
                                     submitToFinish: !multiline, onCommit: onCommit, onFocusChange: onFocusChange))
    }

    func inputActions(_ session: FieldInputSession) -> some View {
        scrollDismissesKeyboard(.immediately)
            .scrollBounceBehavior(.always, axes: .vertical)
            // Short forms may not begin a scroll; the same vertical gesture still gives the screen back.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { drag in
                guard session.isEditing, abs(drag.translation.height) > abs(drag.translation.width) else { return }
                session.finish()
            })

    }
}

// Keep one native TextField; only the explicit prompt depends on its focus.
struct ExampleInputField: View {
    let title: String
    @Binding var text: String
    let example: Text
    let session: FieldInputSession
    var axis: Axis = .horizontal
    var onCommit: ((String) -> Void)? = nil
    var onFocusChange: ((Bool) -> Void)? = nil
    @State private var editing = false

    var body: some View {
        TextField(title, text: $text, prompt: editing ? Text(verbatim: "") : example, axis: axis)
            .managedTextInput($text, session: session, multiline: axis == .vertical,
                              onCommit: onCommit, onFocusChange: { editing = $0; onFocusChange?($0) })
            .onDisappear { editing = false }
    }
}

struct ClassificationField<Content: View>: View {
    let title: String
    var missing = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(missing ? RecipePalette.mutedRed : RecipePalette.fieldLabel)
            content()
                .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CatalogSearchBar: View {
    @Binding var query: String
    let prompt: String
    let session: FieldInputSession
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $query)
                .managedTextInput($query, session: session, key: .search)
                .accessibilityIdentifier("catalog-search-field")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 36, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜尋文字")
                .accessibilityIdentifier("catalog-clear-search")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 13))
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }
}

struct KindList<Row: View, Leading: View>: View {
    @EnvironmentObject private var notebook: Notebook
    let kind: Kind
    let query: String
    @Binding var shelf: String?
    var expandByDefault = false
    var pinsShelves = false
    var pinnedTools: AnyView? = nil
    var revealID: String? = nil
    var onDelete: ((Entry) -> Void)? = nil
    var shelfHeader: ((Shelf) -> AnyView)? = nil
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var row: (Entry) -> Row
    @State private var expansionOverrides: Set<String> = []

    private func isExpanded(_ id: String) -> Bool {
        expandByDefault != expansionOverrides.contains(id)
    }

    private struct RowInfo: Identifiable {
        let entry: Entry
        let depth: Int
        var id: String { entry.id }
    }
    private func byName(_ lhs: Entry, _ rhs: Entry) -> Bool {
        Notebook.namePrecedes(lhs.name, rhs.name, lhsID: lhs.id, rhsID: rhs.id)
    }
    private func rows(_ entries: [Entry], depth: Int = 0) -> [RowInfo] {
        entries.sorted(by: byName).flatMap { entry in
            [RowInfo(entry: entry, depth: depth)]
            + (isExpanded(entry.id) ? rows(entry.children, depth: depth + 1) : [])
        }
    }
    private var shelves: [Shelf] { notebook.shelves(kind) }
    private var found: [Entry] {
        shelves.flatMap(\.entries).flatMap(\.flat).filter { item in
            ([item.name] + (notebook.item(kind, item.id)?.aliases ?? [])).contains {
                $0.localizedStandardContains(query)
            }
        }.sorted(by: byName)
    }
    private func categoryChip(_ title: String, value: String?) -> some View {
        Button { shelf = value } label: {
            Text(title).font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, compactShelves ? 5 : 8)
                .foregroundStyle(shelf == value ? Color.white : Color.primary)
                .background(shelf == value ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
                .frame(minHeight: compactShelves ? 44 : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("shelf-" + title)
        .accessibilityAddTraits(shelf == value ? .isSelected : [])
    }

    private var compactShelves: Bool { pinsShelves || pinnedTools != nil }

    private var shelfChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip("全部", value: nil)
                ForEach(shelves) { item in categoryChip(item.name, value: item.name) }
            }
            .padding(.horizontal, compactShelves ? 16 : 0)
            .padding(.vertical, compactShelves ? 0 : 3)
        }
        .accessibilityIdentifier("catalog-shelves")
    }

    var body: some View {
        VStack(spacing: 0) {
            if pinsShelves && query.isEmpty { shelfChips }
            scrollingList
        }
    }

    private var scrollingList: some View {
        ScrollViewReader { scroll in
            Group {
                if let pinnedTools {
                    ScrollView {
                        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                            leading()
                            Section {
                                pickerRows
                            } header: {
                                VStack(spacing: 0) {
                                    pinnedTools
                                    if query.isEmpty { shelfChips }
                                }
                                .background(Color(uiColor: .systemBackground))
                            }
                        }
                    }
                } else {
                    catalogList
                }
            }
            .task(id: revealID) {
                guard let revealID else { return }
                func find(_ entries: [Entry], path: [String]) -> [String]? {
                    for entry in entries {
                        if entry.id == revealID { return path }
                        if let next = find(entry.children, path: path + [entry.id]) { return next }
                    }
                    return nil
                }
                let ancestors = find(shelves.flatMap(\.entries), path: []) ?? []
                if expandByDefault { expansionOverrides.subtract(ancestors) }
                else { expansionOverrides.formUnion(ancestors) }
                await Task.yield()
                guard !Task.isCancelled else { return }
                scroll.scrollTo(revealID, anchor: .center)
            }
            .onChange(of: kind) { _, _ in expansionOverrides = [] }
            .onChange(of: shelves.map(\.name)) { _, names in
                if let selected = shelf, !names.contains(selected) { shelf = nil }
            }
        }
    }

    private var catalogList: some View {
        List {
            leading()
            if query.isEmpty {
                if !pinsShelves { Section { shelfChips } }
                ForEach(shelves.filter { shelf == nil || $0.name == shelf }) { item in
                    Section {
                        ForEach(rows(item.entries)) { info in
                            entryRow(info.entry, depth: info.depth)
                        }
                    } header: {
                        if let shelfHeader { shelfHeader(item).textCase(nil) }
                        else { Text(item.name) }
                    }
                }
            } else if found.isEmpty {
                ContentUnavailableView("找不到\(kind.displayName)", systemImage: "magnifyingglass")
            } else {
                ForEach(found) { item in entryRow(item, depth: nil) }
            }
        }
    }

    @ViewBuilder private var pickerRows: some View {
        if query.isEmpty {
            ForEach(shelves.filter { shelf == nil || $0.name == shelf }) { item in
                Text(item.name).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(rows(item.entries)) { info in pickerRow(info.entry, depth: info.depth) }
            }
        } else if found.isEmpty {
            ContentUnavailableView("找不到\(kind.displayName)", systemImage: "magnifyingglass")
        } else {
            ForEach(found) { item in pickerRow(item, depth: nil) }
        }
    }

    private func pickerRow(_ entry: Entry, depth: Int?) -> some View {
        entryRow(entry, depth: depth)
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .overlay(alignment: .bottom) { Divider().padding(.leading, 16).allowsHitTesting(false) }
    }

    private func entryRow(_ entry: Entry, depth: Int?) -> some View {
        HStack(spacing: 5) {
            if depth != nil {
                if entry.children.isEmpty {
                    Color.clear.frame(width: 36, height: 1).accessibilityHidden(true)
                } else {
                    Button {
                        if !expansionOverrides.insert(entry.id).inserted { expansionOverrides.remove(entry.id) }
                    } label: {
                        Image(systemName: isExpanded(entry.id) ? "chevron.down" : "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel((isExpanded(entry.id) ? "收合" : "展開") + entry.name)
                    .accessibilityIdentifier("expand-" + entry.name)
                }
            }
            row(entry)
        }
        .padding(.leading, CGFloat(depth ?? 0) * 16)
        .id(entry.id)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let onDelete {
                Button { onDelete(entry) } label: { Label("刪除", systemImage: "trash") }
                    .tint(.red)
                    .accessibilityIdentifier("knowledge-swipe-delete")
            }
        }
    }
}

struct CatalogKindPicker: View {
    @Binding var kind: Kind
    var inset: CGFloat = 16
    var bottomInset: CGFloat = 8
    var body: some View {
        Picker("項目類別", selection: $kind) {
            ForEach(Kind.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, inset)
        .padding(.top, 8)
        .padding(.bottom, bottomInset)
    }
}

struct ChooseEntries: View {
    @Environment(\.dismiss) private var dismiss
    let kind: Kind
    @State var selected: [String]
    var onPick: ([String]) -> Void
    @State private var query = ""
    @State private var shelf: String?
    @StateObject private var input = FieldInputSession()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CatalogSearchBar(query: $query, prompt: "搜尋" + kind.displayName, session: input)
                KindList(kind: kind, query: query, shelf: $shelf, pinsShelves: true, leading: { EmptyView() }) { entry in
                    Button {
                        input.finish()
                        if let i = selected.firstIndex(of: entry.id) { selected.remove(at: i) }
                        else { selected.append(entry.id) }
                    } label: {
                        HStack {
                            Image(systemName: selected.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(entry.id) ? Color.accentColor : .secondary)
                            Text(entry.name).foregroundStyle(.primary)
                            Spacer()
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("choice-" + entry.name)
                    .accessibilityAddTraits(selected.contains(entry.id) ? .isSelected : [])
                }
            }
            .inputActions(input)
            .navigationTitle("選" + kind.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onPick(selected); dismiss() }.accessibilityIdentifier("catalog-done")
                }
            }
        }
    }
}

struct Knowledge: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var notebook: Notebook
    @State private var kind = Kind.ingredients
    @State private var query = ""
    @State private var shelf: String?
    @State private var adding: CreateContext?
    @State private var problem: String?
    @State private var removal: Removal?
    @State private var confirming = false
    @StateObject private var input = FieldInputSession()

    private struct CreateContext: Identifiable {
        let id = UUID()
        let kind: Kind
        let shelf: String?
    }

    private struct Removal {
        let kind: Kind
        let shelf: String?
        let title: String
        let items: [KnowledgeItem]
        let recipes: [Recipe]
        var heading: String {
            if shelf == nil || items.isEmpty { return "刪除「\(title)」？" }
            return "刪除「\(title)」及其中 \(items.count) 個物件？"
        }
        var message: String {
            guard shelf != nil else { return itemRemovalMessage(recipes) }
            guard !items.isEmpty else { return "這個次類目前沒有物件。" }
            let names = items.sorted {
                Notebook.namePrecedes($0.name, $1.name, lhsID: $0.id, rhsID: $1.id)
            }.prefix(3).map(\.name).joined(separator: "、")
            return names + (items.count > 3 ? "，另有 \(items.count - 3) 個。" : "。")
        }
    }

    private func prepareRemoval(shelf: String? = nil, entry: Entry? = nil) {
        input.finish()
        let items = shelf.map { notebook.shelfItems(kind, $0) }
            ?? entry.flatMap { notebook.item(kind, $0.id) }.map { [$0] } ?? []
        guard let title = shelf ?? entry?.name, shelf != nil || !items.isEmpty else { return }
        let used = notebook.usedItems(kind, items)
        guard used.isEmpty || (shelf == nil && kind == .ingredients) else {
            problem = shelf == nil ? "「\(title)」仍被食譜使用，不能刪除。"
                : "「\(used[0].name)」仍被食譜使用，未刪除「\(title)」或任何物件。"
            return
        }
        let recipes = shelf == nil && kind == .ingredients
            ? items.first.map { notebook.related(Term(kind, $0.id)) } ?? [] : []
        removal = Removal(kind: kind, shelf: shelf, title: title, items: items, recipes: recipes)
        confirming = true
    }

    private func remove(_ target: Removal) {
        if let name = target.shelf {
            if let error = notebook.deleteShelf(target.kind, name, expectedIDs: Set(target.items.map(\.id))) { problem = error }
            else if shelf == name { shelf = nil }
        } else if let id = target.items.first?.id, !notebook.deleteItem(target.kind, id, confirmedRecipes: Set(target.recipes.map(\.id))) {
            problem = "項目或相關食譜已變更，未刪除。請重新確認。"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            CatalogSearchBar(query: $query, prompt: "搜尋" + kind.displayName, session: input)
            CatalogKindPicker(kind: $kind, bottomInset: query.isEmpty ? 0 : 8)
            KindList(kind: kind, query: query, shelf: $shelf,
                     expandByDefault: true, pinsShelves: true, onDelete: { prepareRemoval(entry: $0) },
                     shelfHeader: { group in
                         AnyView(KnowledgeShelfHeader(name: group.name, input: input) { revised in
                             if let error = notebook.renameShelf(kind, group.name, to: revised) { problem = error }
                             else if shelf == group.name { shelf = revised }
                         } remove: { prepareRemoval(shelf: group.name) }.id(group.name))
                     }, leading: { EmptyView() }) { entry in
                NavigationLink {
                    EntryPage(kind: kind, name: entry.id)
                } label: {
                    StepItemRowLayout {
                        Text(entry.name)
                            .font(kind == .ingredients ? .title3 : .body)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let names = notebook.item(kind, entry.id)?.aliases, !names.isEmpty {
                            Text(names.joined(separator: "、"))
                                .listPreviewStyle()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("knowledge-" + entry.name)
            }.id(kind)
        }
        .inputActions(input)
        .onChange(of: kind) { _, _ in input.finish(); query = ""; shelf = nil }
        .navigationTitle("知識庫")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Button { input.finish(); adding = .init(kind: kind, shelf: shelf) } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .accessibilityLabel("新增物件")
                .accessibilityIdentifier("knowledge-new")
            }
        }
        .sheet(item: $adding) { context in
            ItemEditor(kind: context.kind, existing: nil, startingNote: "", startingShelf: context.shelf)
        }
        .alert(removal?.heading ?? "", isPresented: $confirming, presenting: removal) { target in
            Button("取消", role: .cancel) {}
            Button("刪除", role: .destructive) { remove(target) }
        } message: { target in Text(target.message) }
        .alert("未能更新知識庫", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("好", role: .cancel) { problem = nil }
        } message: { Text(problem ?? "") }
    }
}

private struct KnowledgeShelfHeader: View {
    let name: String
    let input: FieldInputSession
    let rename: (String) -> Void
    let remove: () -> Void
    @State private var draft = ""

    var body: some View {
        HStack {
            ExampleInputField(title: "次類名稱", text: $draft, example: Text("次類名稱"),
                              session: input, onCommit: { value in
                    let revised = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft = name
                    if revised != name { rename(revised) }
                }, onFocusChange: { if !$0 { draft = name } })
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("knowledge-shelf-name-" + name)
                .onAppear { draft = name }
            Button(action: remove) {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("刪除次類「" + name + "」")
            .accessibilityIdentifier("knowledge-shelf-delete-" + name)
        }
    }
}

struct EntryPage: View {
    @EnvironmentObject private var notebook: Notebook
    let kind: Kind
    let name: String

    var body: some View {
        if let item = notebook.item(kind, name) {
            ItemEditor(kind: kind, existing: item, startingNote: notebook.note(Term(kind, name)),
                       startingParent: item.parentID.map { notebook.name(kind, $0) } ?? "")
        } else {
            ContentUnavailableView("找不到物件", systemImage: "questionmark.folder")
        }
    }
}

struct ItemEditor: View {
    @EnvironmentObject private var notebook: Notebook
    @Environment(\.dismiss) private var dismiss
    @Environment(\.homeExit) private var homeExit
    @State private var kindName: String
    let existing: KnowledgeItem?
    let onSaved: ((KnowledgeItem) -> Void)?
    @StateObject private var input = FieldInputSession()
    @State private var name: String
    @State private var shelf: String
    @State private var parentName: String
    @State private var aliases: String
    @State private var note: String
    @State private var photoID: UUID?
    @StateObject private var photos = PhotoFlow()
    @State private var error: String?
    @State private var leavePrompt = false
    @State private var deleting = false
    @State private var recipesToUnlink: [Recipe] = []
    @State private var blocked = false
    @State private var homeBaseline: [String]?
    @State private var newItemID = UUID().uuidString
    let startingNote: String
    let startingParent: String
    let editOnly: Bool
    let suppliedHomeExit: HomeExitRoute?
    init(kind: Kind, existing: KnowledgeItem?, startingNote: String, startingShelf: String? = nil,
         startingParent: String = "", editOnly: Bool = false, suppliedHomeExit: HomeExitRoute? = nil,
         onSaved: ((KnowledgeItem) -> Void)? = nil) {
        _kindName = State(initialValue: kind.displayName)
        self.existing = existing
        self.onSaved = onSaved
        self.startingNote = startingNote
        self.startingParent = startingParent
        self.editOnly = editOnly
        self.suppliedHomeExit = suppliedHomeExit
        _parentName = State(initialValue: startingParent)
        _name = State(initialValue: existing?.name ?? "")
        _shelf = State(initialValue: existing?.shelf ?? startingShelf ?? "")
        _aliases = State(initialValue: existing?.aliases.joined(separator: "、") ?? "")
        _note = State(initialValue: startingNote)
        _photoID = State(initialValue: existing?.photoID)
    }
    private var selectedKind: Kind? {
        Kind.allCases.first { Notebook.sameName($0.displayName, clean(kindName)) }
    }
    private var kind: Kind { selectedKind ?? .ingredients }
    private var shelfName: String {
        notebook.shelfNames(kind).first { Notebook.sameName($0, clean(shelf)) } ?? clean(shelf)
    }
    private var parents: [KnowledgeItem] {
        notebook.parents(kind, shelf: shelfName, excluding: existing?.id)
    }
    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameExample: String {
        switch kind {
        case .ingredients: "青蔥"
        case .preparations: "斜切"
        case .methods: "清蒸"
        }
    }
    private var aliasExample: String {
        switch kind {
        case .ingredients: "三層肉、五花肉"
        case .preparations: "去骨、剔骨"
        case .methods: "燙、汆燙"
        }
    }
    private var noteExample: String {
        switch kind {
        case .ingredients: "白色段可先下鍋"
        case .preparations: "斜著切，露出較大的切面"
        case .methods: "水滾再放入鍋中"
        }
    }
    private var dirty: Bool {
        guard let existing else { return false }
        return name != existing.name || shelf != existing.shelf || parentName != startingParent
            || aliases != existing.aliases.joined(separator: "、") || note != startingNote || photoID != existing.photoID
    }
    private var fieldValues: [String] { [kindName, name, shelf, parentName, aliases, note, photoID?.uuidString ?? ""] }

    private var exitRoute: HomeExitRoute? {
        (suppliedHomeExit ?? homeExit)?.checking {
            input.finish()
            let changed = homeBaseline.map { $0 != fieldValues } ?? dirty
            guard changed else { return nil }
            let reason = saveProblem
            let performSave: (() -> Bool)? = reason == nil ? {
                guard persist() else { return false }
                homeBaseline = fieldValues
                return true
            } : nil
            return .init(title: reason == nil ? "要儲存物件的修改嗎？" : "物件還不能儲存",
                         reason: reason, save: performSave)
        }
    }

    private var saveProblem: String? {
        guard selectedKind != nil else { return "請選擇分類。" }
        if clean(name).isEmpty { return "名稱還沒填。" }
        if shelfName.isEmpty { return "次類還沒填。" }
        return notebook.itemSaveProblem(draft, parentName: parentName)
    }
    private var missingRequired: Bool {
        selectedKind == nil || clean(name).isEmpty || shelfName.isEmpty
    }
    private var draft: KnowledgeItem {
        KnowledgeItem(id: existing?.id ?? newItemID, kind: kind.rawValue, shelf: shelfName,
                      name: clean(name),
                      aliases: aliases.components(separatedBy: CharacterSet(charactersIn: "、，,"))
                          .map { clean($0) }.filter { !$0.isEmpty }, photoID: photoID)
    }
    var body: some View {
        if existing == nil {
            NavigationStack { editor }
        } else {
            editor
        }
    }
    private var editor: some View {
        Form {
            ClassificationField(title: "名稱", missing: clean(name).isEmpty) {
                ExampleInputField(title: "名稱", text: $name, example: Text("（必填）" + nameExample).font(.body),
                                  session: input)
                    .font(kind == .ingredients && !name.isEmpty ? .title3 : .body)
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("knowledge-name")
            }
            HStack(alignment: .top, spacing: 12) {
                if existing == nil {
                    hierarchyField("分類", value: $kindName, options: Kind.allCases.map(\.displayName),
                                   example: "（必填）食材", identifier: "knowledge-kind", missing: clean(kindName).isEmpty)
                        .onChange(of: selectedKind) { _, next in
                            shelf = next.flatMap { notebook.shelfNames($0).first } ?? ""
                            parentName = ""
                        }
                } else {
                    ClassificationField(title: "分類") {
                        Text(kind.displayName).foregroundStyle(.primary)
                    }
                }
                hierarchyField("次類", value: $shelf, options: notebook.shelfNames(kind),
                               example: "（必填）乾貨", identifier: "knowledge-shelf",
                               missing: clean(shelf).isEmpty)
                    .onChange(of: shelfName) { _, _ in
                        if !parents.contains(where: { Notebook.sameName($0.name, clean(parentName)) }) {
                            parentName = ""
                        }
                    }
            }
            hierarchyField("上層項目", value: $parentName, options: parents.map(\.name),
                           example: "留空即在根層", identifier: "knowledge-parent", allowEmpty: true)
            ClassificationField(title: "其他名稱") {
                ExampleInputField(title: "其他名稱", text: $aliases, example: Text(aliasExample), session: input)
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("knowledge-aliases")
            }
            Section {
                ExampleInputField(title: "自己的筆記", text: $note, example: Text(noteExample),
                                  session: input, axis: .vertical)
                    .lineLimit(3...8)
                if let photoID {
                    PhotoPreview(flow: photos, id: photoID, entry: "knowledge-photo") { self.photoID = nil }
                }
            } header: {
                HStack {
                    Text("自己的筆記")
                    Spacer(minLength: 0)
                    if photoID == nil {
                        let attachment = $photoID
                        AddPhotoMenu(flow: photos, entry: "knowledge-photo", before: { input.finish() }) { id in
                            if attachment.wrappedValue == nil { attachment.wrappedValue = id }
                        }
                    }
                }
            }
            if let existing {
                existingSections(existing)
            }
        }
        .photoPresentations(photos)
        .inputActions(input)
        .onAppear {
            if homeBaseline == nil {
                if existing == nil, shelf.isEmpty { shelf = notebook.shelfNames(kind).first ?? "" }
                homeBaseline = fieldValues
            }
        }
        .navigationTitle(existing?.name ?? ("新增" + kind.displayName))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(existing != nil)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: leave) {
                    if existing == nil { Text("取消") }
                    else { Label("返回", systemImage: "chevron.left") }
                }
                .accessibilityIdentifier("knowledge-back")
            }
            if existing == nil || dirty {
                ToolbarItem(placement: .confirmationAction) {
                    Button(onSaved == nil ? "儲存" : "儲存並選取", action: save)
                        .accessibilityIdentifier("knowledge-save")
                        .disabled(photos.working || (existing == nil ? missingRequired : saveProblem != nil))
                }
            }
        }
        .homeShortcut(exitRoute)
        .alert(saveProblem == nil ? "要儲存物件的修改嗎？" : "物件還不能儲存", isPresented: $leavePrompt) {
            if saveProblem == nil { Button("儲存", action: save) }
            Button("放棄修改", role: .destructive) { dismiss() }
            Button("繼續編輯", role: .cancel) {}
        } message: {
            if let saveProblem { Text(saveProblem) }
        }
        .alert("未能儲存", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .alert("刪除「\(existing?.name ?? "")」？", isPresented: $deleting) {
            Button("刪除", role: .destructive) {
                if let existing, notebook.deleteItem(kind, existing.id, confirmedRecipes: Set(recipesToUnlink.map(\.id))) {
                    dismiss()
                } else {
                    error = "項目或相關食譜已變更，未刪除。請重新確認。"
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(itemRemovalMessage(recipesToUnlink))
        }
        .alert("食譜仍在使用", isPresented: $blocked) {
            Button("好", role: .cancel) {}
        } message: {
            Text("請先從使用它的食譜移除這筆項目，再回來刪除。")
        }
    }

    @ViewBuilder
    private func existingSections(_ item: KnowledgeItem) -> some View {
        let related = notebook.related(Term(kind, item.id))
        if !editOnly {
            Section("用到它的食譜") {
                if related.isEmpty { Text("目前沒有").foregroundStyle(.secondary) }
                ForEach(related) { recipe in
                    NavigationLink(recipe.name) {
                        RecipePage(recipeID: recipe.id, showHome: true, suppliedHomeExit: exitRoute)
                    }
                        .accessibilityIdentifier("knowledge-related-" + recipe.name)
                }
            }
        }
        Section("查資料") {
            let query = kind == .ingredients ? item.name : item.name + " 料理"
            let filter: [URLQueryItem] = kind == .ingredients ? [URLQueryItem(name: "tbm", value: "isch")] : []
            if let google = lookup("www.google.com", "/search", filter + [URLQueryItem(name: "q", value: query)]) {
                Link(kind == .ingredients ? "Google 圖片" : "Google 搜尋", destination: google)
            }
            if let wiki = lookup("zh.wikipedia.org", "/w/index.php", [URLQueryItem(name: "search", value: item.name)]) {
                Link("維基百科", destination: wiki)
            }
        }
        if !editOnly {
            Section {
                Button("刪除項目", role: .destructive) {
                    if related.isEmpty || kind == .ingredients {
                        recipesToUnlink = related
                        deleting = true
                    } else {
                        blocked = true
                    }
                }
            }
        }
    }

    private func leave() {
        guard !photos.working else { return }
        if dirty { leavePrompt = true }
        else { dismiss() }
    }

    private func lookup(_ host: String, _ path: String, _ items: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"; components.host = host
        components.path = path; components.queryItems = items
        return components.url
    }

    private func hierarchyField(_ title: String, value: Binding<String>, options: [String],
                                example: String, identifier: String, allowEmpty: Bool = false,
                                missing: Bool = false) -> some View {
        ClassificationField(title: title, missing: missing) {
            HStack(spacing: 4) {
                ExampleInputField(title: title, text: value, example: Text(example), session: input)
                    .accessibilityIdentifier(identifier + "-text")
                Menu {
                    if allowEmpty { Button("清空上層項目") { input.finish(); value.wrappedValue = "" } }
                    ForEach(options, id: \.self) { option in
                        Button {
                            input.finish()
                            value.wrappedValue = option
                        } label: {
                            if option == value.wrappedValue { Label(option, systemImage: "checkmark") }
                            else { Text(option) }
                        }
                        .accessibilityIdentifier(identifier + "-pick-" + option)
                    }
                } label: {
                    Image(systemName: "chevron.down").frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .menuOrder(.fixed)
                .disabled(options.isEmpty && !allowEmpty)
                .accessibilityLabel("選擇" + title)
                .accessibilityIdentifier(identifier)
            }
        }
    }

    private func save() {
        if persist() { dismiss() }
    }

    private func persist() -> Bool {
        if let saveProblem { error = saveProblem; return false }
        let item = draft
        if let problem = notebook.saveItem(item, note: note, parentName: parentName) { error = problem; return false }
        input.finish()
        if let saved = notebook.item(kind, item.id) { onSaved?(saved) }
        return true
    }
}


private func itemRemovalMessage(_ recipes: [Recipe]) -> String {
    guard !recipes.isEmpty else {
        return "這會刪除這筆項目和它的筆記。若有下層品項，會保留在原次類。"
    }
    let titles = recipes.prefix(3).map { "「" + $0.name + "」" }.joined(separator: "、")
    let others = recipes.count > 3 ? "，另有 \(recipes.count - 3) 篇" : ""
    return "有 \(recipes.count) 篇食譜使用這項食材：\(titles)\(others)。確認刪除會一併從這些食譜移除該食材，但不會刪除食譜。"
}
