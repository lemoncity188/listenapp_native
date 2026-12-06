import SwiftUI
import AVKit

func title(_ item: JSON) -> String { (item["curriculumName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? item["categoryName"] as? String ?? "课程" }
struct RootView: View {
    @EnvironmentObject var session: Session
    @AppStorage("nightMode") private var nightMode = false
    @State private var selectedTab = 0

    private func tabIcon(_ name: String, index: Int) -> Image {
        let config = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)
        let selected = selectedTab == index
        let outline: UIColor
        let fill: UIColor
        if nightMode {
            outline = selected ? UIColor(red: 0.47, green: 0.86, blue: 0.80, alpha: 1) : UIColor(red: 0.65, green: 0.70, blue: 0.69, alpha: 1)
            fill = selected ? UIColor(red: 0.13, green: 0.24, blue: 0.22, alpha: 1) : .clear
        } else {
            outline = selected ? UIColor(red: 0.15, green: 0.65, blue: 0.60, alpha: 1) : .systemGray
            fill = .white
        }
        let size = CGSize(width: 26, height: 26)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            for (symbol, tint) in [(name + ".fill", fill), (name, outline)] {
                guard let layer = UIImage(systemName: symbol, withConfiguration: config) else { continue }
                let origin = CGPoint(x: (size.width - layer.size.width) / 2, y: (size.height - layer.size.height) / 2)
                layer.withTintColor(tint, renderingMode: .alwaysOriginal).draw(at: origin)
            }
        }
        return Image(uiImage: image).renderingMode(.original)
    }
    var body: some View {
        Group {
            if session.token.isEmpty { AuthView() }
            else {
                TabView(selection: $selectedTab) {
                    CategoriesView().tabItem { tabIcon("safari", index: 0); Text("类目") }.tag(0)
                    StudyView().tabItem { tabIcon("book", index: 1); Text("学习") }.tag(1)
                    NavigationStack { ProfileView() }.tabItem { tabIcon("person", index: 2); Text("我的") }.tag(2)
                }
            }
        }.tint(Color(red: 0.15, green: 0.65, blue: 0.60)).overlay { if session.busy { ProgressView().padding(24).background(.regularMaterial).cornerRadius(12) } }
        .disabled(session.busy)
        .overlay(alignment: .top) {
            if !session.successMessage.isEmpty {
                Label(session.successMessage, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(nightMode ? Color(red: 0.66, green: 0.91, blue: 0.85) : Color(red: 0.08, green: 0.37, blue: 0.35))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(nightMode ? Color(red: 0.13, green: 0.24, blue: 0.22) : Color(red: 0.89, green: 0.96, blue: 0.94), in: Capsule())
                    .padding(.top, 8).allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.22), value: session.successMessage)
        .task(id: session.successSequence) {
            guard !session.successMessage.isEmpty else { return }
            do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            session.successMessage = ""
        }
        .alert("提示", isPresented: Binding(get: { !session.message.isEmpty }, set: { if !$0 { session.message = "" } })) { Button("确定") { session.message = "" } } message: { Text(session.message) }
        .preferredColorScheme(nightMode ? .dark : .light)
    }
}
struct CategoriesView: View {
    private let symbols = ["news": "newspaper", "documentary": "flask", "talkshow": "mic", "action": "film", "animation": "paintpalette", "detective": "shield", "live": "video", "moive": "film", "speech": "antenna.radiowaves.left.and.right", "blog": "book"]
    @EnvironmentObject var session: Session
    @State private var categories: [JSON] = []
    @State private var search = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("搜索课程", text: $search).submitLabel(.search)
                        NavigationLink("搜索") { CatalogView(code: "", search: search.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.padding(12).background(Color(.secondarySystemBackground)).cornerRadius(14)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 20) {
                        ForEach(Array(categories.enumerated()), id: \.offset) { _, category in
                            NavigationLink { CatalogView(code: category["code"] as? String ?? "", search: "") } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: symbols[(category["img"] as? String ?? "").lowercased()] ?? "square.grid.2x2").font(.title2).foregroundColor(.teal).frame(width: 56, height: 56).background(Color.teal.opacity(0.1)).cornerRadius(16)
                                    Text(category["desc"] as? String ?? "分类").font(.caption).foregroundColor(.primary)
                                }.frame(maxWidth: .infinity)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(16)
            }.navigationTitle("红狐听力").navigationBarTitleDisplayMode(.inline).toolbar { Button("刷新") { load() } }.task { load() }
        }
    }
    func load() { session.run { try await session.loadProfile(); categories = try await session.post("dict/selectByKind", ["kind": "video"]) as? [JSON] ?? [] } }
}
struct RemotePoster: View {
    let url: String
    var body: some View { AsyncImage(url: URL(string: url)) { image in image.resizable().scaledToFill() } placeholder: { Image(systemName: "play.rectangle").resizable().scaledToFit().padding(8).foregroundColor(.teal) }.frame(width: 56, height: 56).clipped().cornerRadius(8) }
}
struct CatalogView: View {
    @EnvironmentObject var session: Session
    let code: String
    let search: String
    @State private var items: [JSON] = []
    var body: some View {
        ScrollView {
          LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)], alignment: .leading, spacing: 16) {
            ForEach(items.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    if (session.profile["vip"] as? Int ?? 0) == 0 && (items[i]["id"] as? Int ?? 0) != 3 {
                        NavigationLink { ProfileView() } label: { VStack { AsyncImage(url: URL(string: items[i]["poster"] as? String ?? "")) { image in image.resizable().scaledToFit() } placeholder: { Color.gray.opacity(0.08) }.frame(height: 180); Text(title(items[i])).font(.subheadline).foregroundColor(.primary).lineLimit(2).frame(maxWidth: .infinity, minHeight: 40, alignment: .top); Image(systemName: "lock") } }
                    } else { NavigationLink { SeriesView(id: items[i]["id"] as? Int ?? 0, name: title(items[i])) } label: { VStack { AsyncImage(url: URL(string: items[i]["poster"] as? String ?? "")) { image in image.resizable().scaledToFit() } placeholder: { Color.gray.opacity(0.08) }.frame(height: 180); Text(title(items[i])).font(.subheadline).foregroundColor(.primary).lineLimit(2).frame(maxWidth: .infinity, minHeight: 40, alignment: .top) } } }
                    HStack {
                        Button((items[i]["thumbUp"] as? Int ?? 1) == 0 ? "已点赞" : "点赞") { toggle(i, key: "thumbUp", endpoint: "curriculumGoodUserRelated/thumbUp") }
                        Button((items[i]["collection"] as? Int ?? 1) == 0 ? "已收藏" : "收藏") { toggle(i, key: "collection", endpoint: "curriculumScheduleUserRelated/collection") }
                    }.buttonStyle(.bordered)
                }
            }
          }.padding(16)
        }.toolbar(.hidden, for: .tabBar).navigationTitle(search.isEmpty ? "课程" : "搜索结果").navigationBarTitleDisplayMode(.inline).toolbar { Button("刷新") { load() } }.task { load() }
    }
    func load() { session.run { items = try await session.post("category/selectByCategoryNo", ["categoryNo": code, "searchText": search, "categoryId": 0]) as? [JSON] ?? [] } }
    func toggle(_ i: Int, key: String, endpoint: String) {
        let album = items[i]
        guard let id = album["id"] as? Int else { return }
        let next = (album[key] as? Int ?? 1) == 0 ? 1 : 0
        session.run {
            _ = try await session.post(endpoint, ["curriculumId": id, key: next])
            if let index = items.firstIndex(where: { $0["id"] as? Int == id }) { items[index][key] = next }
            if key == "collection" { session.updateFocus(album, collected: next == 0) }
        }
    }
}
struct SeriesView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var downloads: DownloadStore
    let id: Int
    let name: String
    @State private var episodes: [JSON] = []
    var body: some View {
        List {
            ForEach(episodes.indices, id: \.self) { index in
                let episode = episodes[index]
                let locked = (session.profile["vip"] as? Int ?? 0) == 0 && index >= 10
                HStack(spacing: 12) {
                    NavigationLink {
                        if locked { ProfileView() }
                        else { PlayerView(id: episode["id"] as? Int ?? 0) }
                    } label: {
                        HStack(spacing: 12) {
                            RemotePoster(url: episode["thumbnail"] as? String ?? "")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title(episode)).font(.body).foregroundColor(.teal).fixedSize(horizontal: false, vertical: true)
                                if locked { Image(systemName: "lock.fill").font(.caption2) }
                                Text(episode["desc"] as? String ?? episode["curriculumDesc"] as? String ?? "").font(.caption).foregroundColor(.secondary).lineLimit(2)
                            }
                        }
                    }
                    downloadButton(episode)
                }
            }
        }.toolbar(.hidden, for: .tabBar).navigationTitle(name).navigationBarTitleDisplayMode(.inline).toolbar { Button("刷新") { load() } }.task { load() }
    }
    @ViewBuilder func downloadButton(_ item: JSON) -> some View {
        let videoID = item["id"] as? Int ?? 0
        if downloads.running.contains(videoID) { Button { downloads.cancel(videoID) } label: { Image(systemName: "xmark.circle").frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel("取消下载") }
        else if downloads.localURL(videoID) != nil {
            Button {
                session.run {
                    try downloads.remove(videoID)
                    session.showSuccess("本地视频已删除")
                }
            } label: {
                Image(systemName: "trash").foregroundColor(.secondary).frame(width: 44, height: 44)
            }.buttonStyle(.borderless).accessibilityLabel("删除本地视频")
        }
        else { Button { downloads.start(item) } label: { Image(systemName: "arrow.down.circle").frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel("下载视频") }
        if let error = downloads.errors[videoID] { Text(error).font(.caption).foregroundColor(.red) }
    }
    func load() { session.run { episodes = try await session.post("curriculum/selectByCategoryId", ["categoryId": id]) as? [JSON] ?? [] } }
}
struct PlayerView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var downloads: DownloadStore
    @StateObject private var playback = Playback()
    let id: Int
    @State private var deleting = false
    @State private var recording = false
    @State private var selectedForDeletion: Int?
    var body: some View {
        VStack(spacing: 0) {
            VideoPlayer(player: playback.player).frame(height: 230)
            HStack {
                Text(clock(playback.position))
                Slider(value: Binding(get: { playback.position }, set: { playback.seek($0) }), in: 0...max(1, playback.duration))
                Text(clock(playback.duration))
            }.font(.caption.monospacedDigit()).foregroundColor(.secondary).padding(.horizontal, 8)
            ScrollView {
                if playback.segments.isEmpty {
                    Text("暂无记录").font(.caption).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                    ForEach(playback.segments.indices, id: \.self) { index in
                        Button { playback.select(index) } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "heart.fill").font(.title3)
                                Text("\(index + 1)").font(.caption2)
                            }.foregroundColor(playback.active == index ? .teal : .gray)
                        }.contextMenu {
                            Button("删除记录", role: .destructive) { selectedForDeletion = index }
                        }
                    }
                }
            }.padding(8)
            HStack(spacing: 0) {
                if recording {
                    Button("A") { session.run { try playback.recordA() } }.frame(maxWidth: .infinity)
                    Button("B") { session.run { try playback.recordB() } }.frame(maxWidth: .infinity)
                }
                control("后退5秒", "gobackward.5") { playback.seek(playback.position - 5) }
                control("前进5秒", "goforward.5") { playback.seek(playback.position + 5) }
                if recording {
                    control("保存记录", "tray.and.arrow.down") { session.run { try await playback.save(session: session) } }.disabled(!playback.recordsReady)
                    control("清空记录", "trash") { deleting = true }
                } else {
                    control(playback.playing ? "暂停" : "播放", playback.playing ? "pause.fill" : "play.fill") { playback.toggle() }
                    control("上一段", "backward.end.fill") { playback.stepSegment(-1) }
                    control("下一段", "forward.end.fill") { playback.stepSegment(1) }
                    control((playback.detail["specialize"] as? Int) == 0 ? "取消收藏" : "收藏", "flame.fill") { session.run {
                        let value = (playback.detail["specialize"] as? Int ?? 1) == 0 ? 1 : 0
                        _ = try await session.post("curriculumUserDaydayuse/specialize", ["curriculumId": id, "specialize": value])
                        playback.detail["specialize"] = value
                        session.updateEpisodeFocus(id: id, episode: playback.detail, value: value)
                    } }.foregroundColor((playback.detail["specialize"] as? Int) == 0 ? Color(red: 0.15, green: 0.64, blue: 0.41) : .gray)
                }
                if (session.profile["vip"] as? Int) == 8 {
                    control("切换 AB 模式", "arrow.left.arrow.right") { recording.toggle() }
                }
            }.buttonStyle(.plain).padding(.horizontal, 8)
        }.navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
        .task { load() }.onDisappear { playback.stop() }
        .confirmationDialog("确认清空云端AB记录？", isPresented: $deleting) { Button("清空", role: .destructive) { session.run { try await playback.deleteCloud(session: session) } } }
        .confirmationDialog("删除这条记录？", isPresented: Binding(get: { selectedForDeletion != nil }, set: { if !$0 { selectedForDeletion = nil } }), presenting: selectedForDeletion) { index in
            Button("删除", role: .destructive) { playback.remove(index) }
        }
    }
    private func control(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.accessibilityLabel(label)
    }
    private func clock(_ seconds: Double) -> String {
        let t = seconds.isFinite ? Int(max(0, seconds)) : 0
        return String(format: "%d:%02d", t / 60, t % 60)
    }
    func load() { session.run { try await playback.load(id: id, session: session, downloads: downloads) } }
}
struct StudyView: View {
    @EnvironmentObject var session: Session
    var body: some View {
        NavigationStack {
            List {
                VStack(alignment: .leading, spacing: 4) { Text("今天").font(.caption); Text(Date(), style: .date).font(.headline) }.foregroundColor(.white).listRowBackground(Color.teal)
                NavigationLink("离线视频") { DownloadsView() }
                if !session.focusAlbums.isEmpty || !session.listeningEpisodes.isEmpty {
                    Section("专注") {
                        ForEach(Array(session.focusAlbums.enumerated()), id: \.offset) { _, item in NavigationLink(title(item)) { SeriesView(id: item["id"] as? Int ?? 0, name: title(item)) } }
                        ForEach(Array(session.listeningEpisodes.enumerated()), id: \.offset) { _, item in NavigationLink(title(item)) { PlayerView(id: item["id"] as? Int ?? 0) } }
                    }
                }
            }.navigationTitle("我的学习").toolbar { Button("刷新") { load() } }.task { load() }
        }
    }
    func load() { session.run { try await session.loadStudy() } }
}
struct DownloadsView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var downloads: DownloadStore
    var body: some View {
            List {
                ForEach(downloads.running.sorted(), id: \.self) { id in Button("视频 \(id) 下载中，点击取消") { downloads.cancel(id) } }
                ForEach(downloads.items) { item in
                    NavigationLink(item.name) { PlayerView(id: item.id) }
                    Button("删除本地视频", role: .destructive) { session.run { try downloads.remove(item.id) } }
                }
                if downloads.items.isEmpty && downloads.running.isEmpty { Text("暂无下载，请在剧集列表中下载视频") }
            }.navigationTitle("离线视频").toolbar(.hidden, for: .tabBar)
    }
}
struct ProfileView: View {
    @EnvironmentObject var session: Session
    @AppStorage("nightMode") private var nightMode = false
    @State private var feedback = ""
    @State private var vipUser = ""
    private enum ProfileAction: String { case suggestion = "您的宝贵建议", vip = "设置 VIP", logout = "登出", remove = "注销用户" }
    @State private var action: ProfileAction = .suggestion
    @State private var showingDialog = false

    private func present(_ selected: ProfileAction) {
        feedback = ""
        vipUser = ""
        action = selected
        showingDialog = true
    }

    private func confirm() {
        let selected = action
        let content = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = vipUser.trimmingCharacters(in: .whitespacesAndNewlines)
        session.run {
            switch selected {
            case .suggestion:
                _ = try await session.post("suggest/insert", ["userId": session.profile["userId"] ?? 0, "content": content])
                session.showSuccess("感谢反馈")
            case .vip:
                _ = try await session.post("user/setting/vip", ["username": username])
                session.showSuccess("操作成功")
            case .logout:
                try await session.logout()
            case .remove:
                _ = try await session.post("user/removal", ["id": session.profile["userId"] ?? 0])
                try TokenStore.save("")
                session.token = ""
                session.clearUser()
            }
        }
    }
    var body: some View {
            Form {
                HStack(spacing: 16) {
                    AsyncImage(url: URL(string: session.profile["avatar"] as? String ?? "")) { image in image.resizable().scaledToFill() } placeholder: { Image(systemName: "person.circle.fill").resizable().foregroundColor(.secondary) }.frame(width: 60, height: 60).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.profile["name"] as? String ?? session.profile["username"] as? String ?? "我的账号").font(.headline)
                        Text((session.profile["vip"] as? Int ?? 0) == 0 ? "普通用户" : "VIP").font(.subheadline).foregroundColor(.secondary)
                    }
                }
                Toggle("夜间模式", isOn: $nightMode).tint(.teal)
                NavigationLink("会员说明") { MembershipView() }
                Button("建议") { present(.suggestion) }
                if (session.profile["vip"] as? Int) == 8 {
                    Button("设置 VIP") { present(.vip) }
                }
                NavigationLink("隐私政策") { PrivacyView() }
                Button("登出") { present(.logout) }
                Button("注销用户", role: .destructive) { present(.remove) }
            }.navigationTitle("我的").task { session.run { try await session.loadProfile() } }
            .alert(action.rawValue, isPresented: $showingDialog) {
                if action == .suggestion { TextField("请输入建议内容", text: $feedback) }
                if action == .vip { TextField("请输入用户名", text: $vipUser) }
                Button("取消", role: .cancel) {}
                Button("确定") { confirm() }
                    .disabled((action == .suggestion && feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        || (action == .vip && vipUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            } message: {
                if action == .logout { Text("确定退出当前账号吗？") }
                if action == .remove { Text("注销将删除账号，确定继续吗？") }
            }
    }
}
struct MembershipView: View {
    var body: some View {
        ScrollView { VStack(spacing: 24) {
            Text("支付宝二维码").font(.title)
            AsyncImage(url: URL(string: "https://lemoncity.oss-cn-shanghai.aliyuncs.com/zhifubao/zhifubao.png")) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }.frame(width: 250, height: 250)
            Text("请在支付备注里面填写用户名，一个工作日左右开通")
            Text("听力年度VIP ¥88\n听力与单词年度双VIP ¥158")
        }.padding() }.navigationTitle("会员说明")
    }
}
