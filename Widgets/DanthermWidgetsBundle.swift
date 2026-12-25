import SwiftUI
import WidgetKit

@main
struct DanthermWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DanthermHomeWidget()
        DanthermLockWidget()
        if #available(iOS 18.0, *) {
            DanthermQuickBoostControl()
            DanthermFireplaceControl()
            DanthermBonfireControl()
            DanthermOpenSectionControl()
        }
    }
}
