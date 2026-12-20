import CoreLocation
import SwiftUI

/// 收藏城市：搜索（iOS 自带地理编码，不占天气接口额度）、添加、删除、切换。
struct CitySearchView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SavedCity] = []
    @State private var searching = false
    @State private var message: String?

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
                            Label("跟随定位", systemImage: "location.fill")
                            Spacer()
                            if viewModel.selectedCity == nil {
                                Image(systemName: "checkmark").foregroundStyle(.blue)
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
                                VStack(alignment: .leading, spacing: 2) {
                                    Label(city.name, systemImage: "building.2.fill")
                                    if let detail = city.detail, detail != city.name {
                                        Text(detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if viewModel.selectedCity?.id == city.id {
                                    Image(systemName: "checkmark").foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        // 先收集再删，边删边按下标取会错位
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
                    Section { Text(message).foregroundStyle(.secondary) }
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
                                VStack(alignment: .leading, spacing: 2) {
                                    Label(city.name, systemImage: "plus.circle.fill")
                                    if let detail = city.detail, detail != city.name {
                                        Text(detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("城市")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜区县/城市，如：思明区、漳平、新罗区")
            .onSubmit(of: .search) { Task { await search() } }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        message = nil
        defer { searching = false }
        do {
            let placemarks = try await CLGeocoder().geocodeAddressString(q)
            var seen = Set<String>()
            results = placemarks.compactMap { pm in
                guard let loc = pm.location else { return nil }
                // 名称只用编码结果真实层级；坐标用结果精确坐标原样保存，
                // 选思明区就请求思明区坐标，不换成厦门市中心。
                let place = PlaceName.from(pm)
                let city = SavedCity(
                    name: place?.short ?? q,
                    detail: place?.full,
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude
                )
                guard !seen.contains(city.id) else { return nil }
                seen.insert(city.id)
                return city
            }
            if results.isEmpty { message = "没搜到，换个写法试试（拼音/英文也可以）" }
        } catch {
            message = "搜索失败：\(error.localizedDescription)"
        }
    }
}
