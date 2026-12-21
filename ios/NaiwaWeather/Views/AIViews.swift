import SwiftUI

/// 首页一句话卡里的 AI 区：AI 解读 / 穿衣出行 / 问天气。
/// 没配置 AI 时只显示一行入口提示，不影响原有本地总结。
struct AISectionView: View {
    let response: WeatherResponse
    let placeName: String
    var onOpenSettings: () -> Void = {}

    @State private var output = ""
    @State private var outputTitle = ""
    @State private var isRunning = false
    @State private var errorText: String?
    @State private var showChat = false
    @State private var runTask: Task<Void, Never>?

    private var config: AIConfig { AIConfig.current }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(Color.white.opacity(0.18))
            if config.isUsable {
                HStack(spacing: 8) {
                    aiButton("AI 解读", systemImage: "sparkles") {
                        run(title: "AI 解读",
                            prompt: "用一两句话解读现在和今天的天气，提醒最需要注意的一件事。")
                    }
                    aiButton("穿衣出行", systemImage: "tshirt.fill") {
                        run(title: "穿衣出行",
                            prompt: "结合体感温度和未来天气，给今天穿衣和出行建议，简洁分点。上下班时段是 7:30-8:20、11:50-12:30、13:30-14:10、17:00-18:00。")
                    }
                    aiButton("问天气", systemImage: "bubble.left.and.bubble.right.fill") {
                        showChat = true
                    }
                    if isRunning {
                        ProgressView().tint(.white).controlSize(.small)
                    }
                }
                if !output.isEmpty || isRunning {
                    VStack(alignment: .leading, spacing: 4) {
                        if !outputTitle.isEmpty {
                            Text(outputTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Text(output.isEmpty ? "AI 正在想…" : output)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .textSelection(.enabled)
                    }
                }
                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            } else {
                Button {
                    onOpenSettings()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text("配置 AI 后可生成解读、问天气")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .sheet(isPresented: $showChat) {
            AIChatView(response: response, placeName: placeName)
        }
        .onDisappear { runTask?.cancel() }
    }

    private func aiButton(_ title: String, systemImage: String,
                          action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.22), in: Capsule())
        }
        .disabled(isRunning && title != "问天气")
    }

    private func run(title: String, prompt: String) {
        runTask?.cancel()
        output = ""
        outputTitle = title
        errorText = nil
        isRunning = true
        let context = AIWeatherContext.describe(response: response, placeName: placeName)
        let messages = [
            AIMessage(role: "system", content: AIWeatherContext.systemPrompt),
            AIMessage(role: "user", content: "天气数据：\n\(context)\n\n\(prompt)"),
        ]
        let cfg = config
        runTask = Task {
            do {
                for try await delta in AIService.streamChat(config: cfg, messages: messages) {
                    if Task.isCancelled { break }
                    output += delta
                }
            } catch {
                if !Task.isCancelled {
                    errorText = error.localizedDescription
                }
            }
            isRunning = false
        }
    }
}

/// 预警卡里的 AI 解读按钮（有预警且已配置 AI 时出现）。
struct AIWarningExplainView: View {
    let response: WeatherResponse
    let placeName: String

    @State private var output = ""
    @State private var isRunning = false
    @State private var errorText: String?
    @State private var runTask: Task<Void, Never>?

    var body: some View {
        if AIConfig.current.isUsable {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    run()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text(isRunning ? "AI 解读中…" : "AI 解读预警")
                        if isRunning {
                            ProgressView().tint(.white).controlSize(.small)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.22), in: Capsule())
                }
                .disabled(isRunning)
                if !output.isEmpty {
                    Text(output)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                }
                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(.orange)
                }
            }
            .onDisappear { runTask?.cancel() }
        }
    }

    private func run() {
        runTask?.cancel()
        output = ""
        errorText = nil
        isRunning = true
        let context = AIWeatherContext.describe(response: response, placeName: placeName)
        let messages = [
            AIMessage(role: "system", content: AIWeatherContext.systemPrompt),
            AIMessage(role: "user",
                      content: "天气数据：\n\(context)\n\n用大白话解读上面的预警：影响多大、持续多久、要做哪些防范，不要夸大。"),
        ]
        let cfg = AIConfig.current
        runTask = Task {
            do {
                for try await delta in AIService.streamChat(config: cfg, messages: messages) {
                    if Task.isCancelled { break }
                    output += delta
                }
            } catch {
                if !Task.isCancelled { errorText = error.localizedDescription }
            }
            isRunning = false
        }
    }
}

// MARK: - 问天气聊天

struct AIChatView: View {
    let response: WeatherResponse
    let placeName: String

    @Environment(\.dismiss) private var dismiss
    @State private var messages: [ChatBubble] = []
    @State private var input = ""
    @State private var isRunning = false
    @State private var runTask: Task<Void, Never>?

    struct ChatBubble: Identifiable, Equatable {
        let id = UUID()
        var isUser: Bool
        var text: String
    }

    private let quickQuestions = ["明天适合洗车吗？", "这周哪天最适合出门？", "需要带伞吗？", "穿什么合适？"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if messages.isEmpty {
                                Text("基于\(placeName)的多源共识预报回答，只发天气数据和你的问题，不发精确坐标。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 8)
                                ForEach(quickQuestions, id: \.self) { q in
                                    Button(q) { send(q) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                }
                            }
                            ForEach(messages) { bubble in
                                HStack {
                                    if bubble.isUser { Spacer(minLength: 48) }
                                    Text(bubble.text.isEmpty ? "…" : bubble.text)
                                        .font(.subheadline)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(
                                            bubble.isUser ? Color.blue : Color.gray.opacity(0.18),
                                            in: RoundedRectangle(cornerRadius: 16))
                                        .foregroundStyle(bubble.isUser ? Color.white : Color.primary)
                                        .textSelection(.enabled)
                                    if !bubble.isUser { Spacer(minLength: 48) }
                                }
                                .id(bubble.id)
                            }
                        }
                        .padding(16)
                    }
                    .onChange(of: messages) { _, _ in
                        if let last = messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    TextField("问问天气…", text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        send(input)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .disabled(isRunning || input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(12)
            }
            .navigationTitle("问天气")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onDisappear { runTask?.cancel() }
        }
    }

    private func send(_ raw: String) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isRunning else { return }
        input = ""
        messages.append(ChatBubble(isUser: true, text: question))
        messages.append(ChatBubble(isUser: false, text: ""))
        let replyIndex = messages.count - 1
        isRunning = true

        // 历史对话（不含正在生成的空回复）+ 天气上下文放 system。
        var history: [AIMessage] = [
            AIMessage(role: "system",
                      content: AIWeatherContext.systemPrompt + "\n\n天气数据：\n"
                        + AIWeatherContext.describe(response: response, placeName: placeName))
        ]
        for bubble in messages.dropLast() {
            history.append(AIMessage(role: bubble.isUser ? "user" : "assistant",
                                     content: bubble.text))
        }
        let cfg = AIConfig.current
        runTask = Task {
            do {
                for try await delta in AIService.streamChat(config: cfg, messages: history) {
                    if Task.isCancelled { break }
                    if messages.indices.contains(replyIndex) {
                        messages[replyIndex].text += delta
                    }
                }
            } catch {
                if !Task.isCancelled, messages.indices.contains(replyIndex) {
                    messages[replyIndex].text = error.localizedDescription
                }
            }
            isRunning = false
        }
    }
}
