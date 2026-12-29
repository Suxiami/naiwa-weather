import CoreLocation
import SwiftUI


struct CitySearchView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SavedCity] = []
    @State private var searching = false
    @State private var message: String?
    @State private var searchGeneration = 0

    var body: some View {
        NavigationStack {
            List {
                Section("当前") {
                    Button {
                        Haptics.tap()
                        Task { await viewModel.selectCity(nil) }
                        dismiss()
                    } label: {
                        HStack {
                            Label("跟随定位", systemImage: "location")
                            Spacer()
                            if viewModel.selectedCity == nil {
                                Image(systemName: "checkmark").foregroundStyle(WTheme.green)
                                    .accessibilityLabel("当前选中")
                            }
                        }
                    }
                    ForEach(viewModel.savedCities) { city in
                        Button {
                            Haptics.tap()
                            Task { await viewModel.selectCity(city) }
                            dismiss()
                        } label: {
                            HStack {
                                cityRow(city: city, systemImage: "mappin.and.ellipse")
                                Spacer()
                                if viewModel.selectedCity?.id == city.id {
                                    Image(systemName: "checkmark").foregroundStyle(WTheme.green)
                                        .accessibilityLabel("当前选中")
                                }
                            }
                        }
                    }
                    .onMove { offsets, destination in
                        viewModel.moveCities(fromOffsets: offsets, toOffset: destination)
                    }
                    .onDelete { offsets in

                        let targets = offsets.map { viewModel.savedCities[$0] }
                        for city in targets {
                            viewModel.removeCity(city)
                        }
                    }
                }
                if searching {
                    Section { HStack { ProgressView(); Text("搜索中…") } }
                }
                if let message {
                    Section {
                        ContentUnavailableView(
                            "没找到",
                            systemImage: "magnifyingglass",
                            description: Text(message)
                        )
                    }
                }
                if !results.isEmpty {
                    Section("搜索结果，点一下收藏") {
                        ForEach(results) { city in
                            Button {
                                viewModel.addCity(city)
                                Haptics.success()
                                Task { await viewModel.selectCity(city) }
                                dismiss()
                            } label: {
                                cityRow(city: city, systemImage: "plus.circle")
                            }
                        }
                    }
                }
            }
            .navigationTitle("城市")
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜区县/城市，如：思明区、漳平、新罗区")
            .searchSuggestions {
                if query.isEmpty {
                    ForEach(["新罗区", "思明区", "漳平市", "武平县"], id: \.self) { suggestion in
                        Text(suggestion).searchCompletion(suggestion)
                    }
                }
            }
            .onSubmit(of: .search) { Task { await search() } }
            .onChange(of: query) { _, newValue in

                searchGeneration += 1
                results = []
                message = nil
                searching = false
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                guard trimmed.count >= 2 else { return }
                let generation = searchGeneration
                Task {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard generation == searchGeneration,
                          query.trimmingCharacters(in: .whitespaces) == trimmed else { return }
                    await search()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if viewModel.savedCities.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func cityRow(city: SavedCity, systemImage: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(WTheme.green)
                .frame(width: 30, height: 30)
                .background(WTheme.green.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(city.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary)
                if let subtitle = subtitle(for: city) {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }


    private func subtitle(for city: SavedCity) -> String? {
        var parts: [String] = []
        if let detail = city.detail, detail != city.name {
            parts.append(detail)
        } else {
            let admin = [city.admin2, city.admin3]
                .compactMap { $0 }
                .filter { !$0.isEmpty && $0 != city.name }
            if !admin.isEmpty {
                parts.append(admin.joined())
            }
        }
        if let elevation = city.elevation {
            parts.append("海拔 \(Int(elevation.rounded()))m")
        }
        if let population = city.population, population > 0 {
            if population >= 10000 {
                parts.append(String(format: "人口 %.1f万", Double(population) / 10000))
            } else {
                parts.append("人口 \(population)")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searchGeneration += 1
        let generation = searchGeneration
        searching = true
        message = nil
        defer { if generation == searchGeneration { searching = false } }
        do {
            let placemarks = try await CLGeocoder().geocodeAddressString(q)
            guard generation == searchGeneration else { return }
            var seen = Set<String>()
            results = placemarks.compactMap { pm in
                guard let loc = pm.location else { return nil }


                let place = PlaceName.from(pm)
                let city = SavedCity(
                    name: place?.short ?? q,
                    detail: place?.full,
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude,

                    elevation: loc.verticalAccuracy >= 0 ? loc.altitude : nil,
                    admin2: pm.locality ?? pm.subAdministrativeArea,
                    admin3: pm.subLocality
                )
                guard !seen.contains(city.id) else { return nil }
                seen.insert(city.id)
                return city
            }
            if results.isEmpty { message = "没搜到，换个写法试试（拼音/英文也可以）" }
        } catch {
            guard generation == searchGeneration else { return }
            if let geocodeError = error as? CLError {
                switch geocodeError.code {
                case .geocodeFoundNoResult:
                    message = "没搜到，换个写法试试（拼音/英文也可以）"
                case .network:
                    message = "当前没网，联网后再搜。"
                case .denied:
                    message = "定位权限没开，搜索用不了。"
                default:
                    message = "搜索失败，稍后再试。"
                }
            } else {
                message = "搜索失败，稍后再试。"
            }
        }
    }
}
