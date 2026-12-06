import SwiftUI
import UIKit
@main struct RedFoxListenApp: App {
    @StateObject private var session = Session()
    @StateObject private var downloads = DownloadStore()
    init() {
        let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .medium)
        let arrow = UIImage(systemName: "chevron.left", withConfiguration: config)
        let bar = UINavigationBar.appearance()
        bar.backIndicatorImage = arrow
        bar.backIndicatorTransitionMaskImage = arrow
    }
    var body: some Scene { WindowGroup { RootView().environmentObject(session).environmentObject(downloads).tint(.teal) } }
}
