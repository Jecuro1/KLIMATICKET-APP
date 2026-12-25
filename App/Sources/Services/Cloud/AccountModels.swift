#if !NOACCOUNTS
import Foundation
import KlimaCloud

/// Which model `app.account` is (docs/CLOUD_SUPABASE.md §10).
@MainActor
enum AccountModels {
    static func make(config: AppConfig, replacement: LocalDataReplacement) -> any AccountModel {
        #if DEBUG || !APPSTORE   // the CI scenes and the performance runs never touch the network
        if LaunchMode.isSandboxed || LaunchMode.cloudScene != nil {
            let scene = LaunchMode.cloudScene.flatMap(DemoAccountScene.init) ?? LaunchMode.screenshotScreen.flatMap(CloudScenes.account(for:))
            return scene.map { DemoAccountModel($0) } ?? NoAccountModel()
        }
        #endif
        guard config.cloudProject != nil else { return NoAccountModel() }
        return NoAccountModel()   // MARK: cloud – client track: CloudAccountModel(project: project, replacement: replacement)
    }
}
#endif
