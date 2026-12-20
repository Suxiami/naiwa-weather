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
                                Label(city.name, systemImage: "building.2.fill")
                                Spacer()
                                if viewModel.selectedCity?.id == city.id {
                                    Image(systemName: "checkmark").foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets {
                            viewModel.removeCity(viewModel.savedCities[i])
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
                                Label(city.name, systemImage: "plus.circle.fill")
                            }
                        }
                    }
                }
            }
            .navigationTitle("城市")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜城市，如：厦门、北京、Tokyo")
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
            results = placemarks.compactMap { pm in
                guard let loc = pm.location else { return nil }
                let name = [pm.locality, pm.administrativeArea, pm.country]
                    .compactMap { $0 }
                    .reduce(into: [String]()) { acc, part in
                        if !acc.contains(part) { acc.append(part) }
                    }
                    .joined(separator: " · ")
                return SavedCity(
                    name: name.isEmpty ? q : name,
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude
                )
            }
            if results.isEmpty { message = "没搜到，换个写法试试（拼音/英文也可以）" }
        } catch {
            message = "搜索失败：\(error.localizedDescription)"
        }
    }
}
