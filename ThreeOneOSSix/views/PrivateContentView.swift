import SwiftUI

enum VintageCatalogScope: String { case all = "PATCHES", aim = "AIM", skin = "SKIN", misc = "MISC" }

struct PrivateContentView: View {
    var scope: VintageCatalogScope = .all
    var collection: String? = nil
    init(scope: VintageCatalogScope = .all, collection: String? = nil) {
        self.scope = scope
        self.collection = collection
        _category = State(initialValue: scope == .skin ? .skin : (scope == .misc ? .fps : .boost))
    }
    @State private var gameMax = false
    private var availableCategories: [VintageCategory] {
        scope == .misc ? [.fps, .holo] : VintageCategory.allCases
    }
    private func skinCollection(_ name: String) -> String {
        let value = name.uppercased()
        if value.contains("ALOK") { return "ALOK COLLECTION" }
        if value.contains("DMITR") { return "DMITRI COLLECTION" }
        return "OTHER SKINS"
    }
    private var collections: [String] {
        Array(Set(localItems.map { skinCollection($0.displayName) } + remoteItems.map { skinCollection($0.title) })).sorted()
    }
    private func collectionCount(_ name: String) -> Int {
        localItems.filter { skinCollection($0.displayName) == name }.count + remoteItems.filter { skinCollection($0.title) == name }.count
    }
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var license: LicenseSession
    @EnvironmentObject private var store: PatchProjectStore
    @EnvironmentObject private var draftCoordinator: PatchDraftCoordinator
    @State private var assets: [PrivateContentAsset] = []
    @State private var category: VintageCategory = .boost
    @State private var search = ""
    @State private var showCreate = false
    @State private var busy = false
    @State private var message = ""
    @State private var restoreRequested = false
    @State private var confirm = false
    @State private var hasCatalog = false
    @State private var showRecovery = false
    @State private var recoveryWorking = false
    @State private var remoteOperation: VintageOperationState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var remoteCatalogEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "RemotePatchCatalogEnabled") as? Bool ?? true
    }

    private var remoteItems: [PrivateContentAsset] {
        guard remoteCatalogEnabled else { return [] }
        let localIDs = Set(store.items.map { $0.id.uuidString.lowercased() })
        return assets.filter {
            $0.category == category.rawValue && !localIDs.contains($0.package_id.lowercased())
        }.filter { collection == nil || skinCollection($0.title) == collection }
        // Remote metadata does not assert Max compatibility; never guess a target.
        .filter { _ in scope != .aim || !gameMax }
    }

    private var localItems: [PatchLibraryItem] {
        store.items.filter { $0.vintageCategory == category }
            .filter { collection == nil || skinCollection($0.displayName) == collection }
            .filter { item in
                guard scope == .aim else { return true }
                if item.id.uuidString == "1F1E6842-F57A-48E0-88B8-BFD7E91D0F85" { return false }
                let identifiers = item.project?.allBundleIdentifiers ?? []
                if gameMax { return identifiers.contains("com.dts.freefiremax") }
                return !identifiers.contains("com.dts.freefiremax") || identifiers.contains("com.dts.freefireth")
            }
    }

    private var matchingRemote: [PrivateContentAsset] {
        query.isEmpty ? remoteItems : remoteItems.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private var matchingLocal: [PatchLibraryItem] {
        guard !query.isEmpty else { return localItems }
        return localItems.filter { item in
            let fields = [item.displayName, item.project?.name, item.packageURL.lastPathComponent].compactMap { $0 }
            return fields.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        List {
            banner
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(VintageTheme.background)

            if scope == .all || scope == .misc {
            Picker("Раздел", selection: $category) {
                ForEach(availableCategories, id: \.self) { section in
                    Text(verbatim: section.rawValue).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            .listRowBackground(VintageTheme.background)

            }
            if scope == .aim {
                Picker("Игра", selection: $gameMax) {
                    Text("Free Fire · Normal").tag(false)
                    Text("Free Fire Max").tag(true)
                }.pickerStyle(.segmented).listRowBackground(Color.clear)
                Text(gameMax ? "FF MAX" : "FF NORMAL").font(.caption.bold()).foregroundStyle(VintageTheme.secondary)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if scope == .skin && collection == nil && query.isEmpty {
                ForEach(collections, id: \.self) { name in
                    NavigationLink { PrivateContentView(scope: .skin, collection: name) } label: {
                        fileRow(title: name, subtitle: "\(collectionCount(name)) Patches", icon: "tshirt")
                    }.listRowBackground(cardBackground).listRowSeparator(.hidden)
                }
            }

            AppSearchField(text: $search, prompt: language.text("patch.search"),
                           clearLabel: language.text("common.clear"))
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(VintageTheme.background)

            if !message.isEmpty && (hasCatalog || store.items.isEmpty) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
                    if !hasCatalog {
                        Button("Повторить") { Task { await refresh() } }.disabled(busy)
                    }
                }
                .listRowSeparator(.hidden)
            }

            if scope != .skin || collection != nil || !query.isEmpty {
            ForEach(matchingRemote) { asset in
                NavigationLink {
                    remoteDetail(asset)
                } label: {
                    fileRow(title: asset.title, subtitle: "Защищённый файл", icon: category.icon)
                }
                .listRowBackground(cardBackground)
                .listRowSeparator(.hidden)
            }

            ForEach(matchingLocal) { item in
                localRow(item)
                    .deleteDisabled(item.isBundled)
                    .listRowBackground(cardBackground)
                    .listRowSeparator(.hidden)
            }
            .onDelete { offsets in
                let items = matchingLocal
                for index in offsets where !items[index].isBundled { store.delete(items[index]) }
            }

            }
            if matchingRemote.isEmpty && matchingLocal.isEmpty {
                if busy || store.isBusy {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                        .listRowSeparator(.hidden)
                } else if !localItems.isEmpty || !remoteItems.isEmpty {
                    emptyRow(language.text("patch.search_empty"), icon: "magnifyingglass")
                        .listRowSeparator(.hidden)
                } else {
                    emptyRow("В разделе \(category.rawValue) пока нет файлов", icon: "shippingbox")
                        .listRowSeparator(.hidden)
                }
            }
        }
        .animation(animations && !reduceMotion ? .easeInOut(duration: 0.2) : nil, value: category)
        .animation(animations && !reduceMotion ? .easeInOut(duration: 0.15) : nil, value: query)
        .onChange(of: category) { _ in VintageSoundManager.shared.play(.tap) }
        .onChange(of: gameMax) { _ in VintageSoundManager.shared.play(.tap) }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(VintageTheme.background)
        .navigationTitle(collection ?? scope.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { showRecovery = true } label: {
                    Image(systemName: "arrow.uturn.backward.circle")
                }
                .accessibilityLabel(language.text("patch.recovery.title"))
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showCreate = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(language.text("patch.new"))
                    .disabled(store.isBusy)
            }
        }
        .sheet(isPresented: $showRecovery) {
            NavigationStack {
                AppliedPatchRecoveryView(store: store, isWorking: $recoveryWorking)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(language.text("common.done")) { showRecovery = false }
                                .disabled(recoveryWorking)
                        }
                    }
            }
        }
        .sheet(isPresented: $showCreate) {
            PatchProjectEditorView(existingProject: nil, passwordIsProtected: false) { project, password in
                store.create(project: project, password: password, category: category)
            }
        }
        .sheet(item: $draftCoordinator.request) { request in
            PatchProjectEditorView(existingProject: nil, passwordIsProtected: false, initialDraft: request.draft) { project, password in
                store.create(project: project, password: password, category: category)
                draftCoordinator.clear()
            }
        }
        .alert(item: $store.alert) { alert in
            Alert(title: Text(language.text(alert.titleKey)),
                  message: Text(alert.message(language: language)),
                  dismissButton: .default(Text(language.text("common.ok"))))
        }
        .task {
            switch scope { case .skin: category = .skin; case .misc: category = .fps; default: category = .boost }
            await refresh()
        }
        .refreshable { await refresh() }
        .onAppear { consumeImport() }
        .onChange(of: draftCoordinator.importRequest?.id) { _ in consumeImport() }
    }

    private var banner: some View {
        VintageCard {
            HStack(spacing: 16) {
                Image(systemName: scope == .aim ? "scope" : category.icon).font(.title)
                VStack(alignment: .leading, spacing: 5) {
                    Text(scope == .skin ? "MOD SKIN" : (scope == .aim ? "AIM" : category.rawValue.uppercased())).font(.headline)
                    Text(scope == .skin ? "Collection of character skins" : "Select an available patch").font(.caption).foregroundStyle(VintageTheme.secondary)
                }
            }
        }.padding(.horizontal, 16).padding(.bottom, 12)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 19)
            .fill(LinearGradient(colors: [VintageTheme.elevated, VintageTheme.card],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 19).stroke(VintageTheme.accent.opacity(0.18)))
            .padding(.horizontal, 6).padding(.vertical, 4)
    }

    private func fileRow(title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3.weight(.medium)).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(LinearGradient(colors: [Color.white.opacity(0.13), VintageTheme.elevated],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if scope == .aim {
                Text("INJECT").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 7)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.55)))
            } else {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(VintageTheme.secondary)
            }
        }
        .padding(.vertical, scope == .aim ? 7 : 14)
    }

    @ViewBuilder
    private func localRow(_ item: PatchLibraryItem) -> some View {
        let name = item.displayName
        if item.isLocked {
            Button { store.requestUnlock(for: item) } label: {
                fileRow(title: name, subtitle: language.text("patch.tap_to_unlock"), icon: "lock.fill")
            }.buttonStyle(VintageNavigationStyle())
        } else {
            NavigationLink {
                PatchProjectDetailView(store: store, projectID: item.id)
            } label: {
                let count = (item.project?.rules.count ?? 0) + (item.project?.directories.count ?? 0)
                let subtitle = language.text(item.summary.schemaVersion >= 2 ? "patch.workspace_items_count" : "patch.rules_count",
                                             Int64(count))
                fileRow(title: name, subtitle: subtitle, icon: category.icon)
            }
        }
    }

    private func emptyRow(_ title: String, icon: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: AppTheme.emptyIconSize, weight: .light))
            Text(title).font(.headline).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 64)
    }

    private func remoteDetail(_ asset: PrivateContentAsset) -> some View {
        let applied = UUID(uuidString: asset.package_id).flatMap {
            DevicePatchService.latestReceipt(projectID: $0)
        } != nil
        return List {
            Section { VintageBanner(title: asset.title, subtitle: asset.category.uppercased()) }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section {
                LabeledContent("Раздел", value: asset.category)
                LabeledContent("Размер", value: ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
            }
            Section {
                Button {
                    restoreRequested = false
                    confirm = true
                } label: {
                    Label("Применить", systemImage: "bolt.fill")
                        .font(.headline.bold()).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, scope == .aim ? 7 : 14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14))
                }.disabled(busy || applied)
                if applied {
                    Button(role: .destructive) {
                        restoreRequested = true
                        confirm = true
                    } label: { Label("Восстановить", systemImage: "arrow.uturn.backward.circle") }
                    .disabled(busy)
                }
            }
            if busy { ProgressView() }
            if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden)
        .background(VintageTheme.background)
        .overlay {
            if let state = remoteOperation {
                OperationStatusView(state: state, title: asset.title, detail: message,
                                    close: { remoteOperation = nil })
            }
        }
        .onChange(of: remoteOperation) { state in
            guard let state else { return }
            if !state.working {
                VintageResultFeedback.play(success: state != .failed, restored: state == .restored)
            }
        }
        .navigationTitle(asset.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
        .onAppear { if !busy { remoteOperation = nil } }
        .onDisappear { if !busy { remoteOperation = nil } }
        .confirmationDialog(restoreRequested ? "Восстановить оригинальные файлы?" : "Применить выбранный файл?",
                            isPresented: $confirm, titleVisibility: .visible) {
            Button(restoreRequested ? "Восстановить" : "Применить") {
                let restore = restoreRequested
                Task { await perform(asset, restore: restore) }
            }
            Button("Отмена", role: .cancel) {}
        } message: { Text(asset.title) }
    }

    private func consumeImport() {
        guard let request = draftCoordinator.importRequest else { return }
        draftCoordinator.clearImport()
        category = .boost
        search = ""
        store.importPackage(from: request.source)
    }

    @MainActor private func refresh() async {
        guard remoteCatalogEnabled else {
            assets = []
            hasCatalog = true
            message = ""
            return
        }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            assets = try await PrivateContentClient.shared.catalog(license.contentCredentials())
            hasCatalog = true
            message = ""
        } catch {
            guard !Task.isCancelled else { return }
            message = error.localizedDescription
        }
    }

    @MainActor private func perform(_ asset: PrivateContentAsset, restore: Bool) async {
        guard !busy else { return }
        busy = true
        message = restore ? "Восстанавливаем оригиналы…" : "Проверяем доступ и загружаем файл…"
        remoteOperation = restore ? .restoring : .processing
        defer { busy = false }
        do {
            guard await license.checkForApply() else {
                message = license.message.isEmpty ? "Сервер не подтвердил доступ." : license.message
                remoteOperation = .failed
                return
            }
            if restore {
                guard let id = UUID(uuidString: asset.package_id), let receipt = DevicePatchService.latestReceipt(projectID: id) else {
                    message = "Резервная копия для восстановления не найдена."
                    remoteOperation = .failed
                    return
                }
                try await Task.detached(priority: .userInitiated) { try DevicePatchService.restore(receipt: receipt) }.value
                message = "Оригинальные файлы восстановлены."
                remoteOperation = .restored
            } else {
                let project = try await PrivateContentClient.shared.project(asset, credentials: license.contentCredentials())
                guard await license.checkForApply() else {
                message = license.message.isEmpty ? "Сервер не подтвердил доступ." : license.message
                remoteOperation = .failed
                return
            }
                _ = try await Task.detached(priority: .userInitiated) { try DevicePatchService.apply(project: project) }.value
                message = "Файл применён."
                remoteOperation = .applied
            }
        } catch PatchPackageError.projectAlreadyApplied {
            remoteOperation = .failed
            message = "Этот файл уже применён. Для повторного применения сначала восстанови оригинал."
        } catch PatchPackageError.missingAppGroup {
            remoteOperation = .failed
            message = language.text("appgroup.message")
        } catch PatchPackageError.accessUnavailable {
            remoteOperation = .failed
            message = language.text("patch.error.access_unavailable")
        } catch {
            remoteOperation = .failed
            message = (error as? PrivateContentError)?.localizedDescription
                ?? "Не удалось применить изменение. Проверь доступ к приложению и выбранный файл."
        }
    }
}
