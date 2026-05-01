import UIKit

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        if shortcutItem.type.hasSuffix("addFood") {
            NotificationCenter.default.post(name: .ctOpenAddMeal, object: nil)
        }
        completionHandler(true)
    }
}
