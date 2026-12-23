import SwiftUI
import WidgetKit

/// Everything Rumosol shows outside the app: the workout Live Activity, the
/// Today widget on the Home Screen, and the Lock Screen accessories, check-in
/// among them.
@main
struct KhepriWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        TodayWidget()
        CheckInWidget()
        LockScreenWidget()
        CheckInAccessoryWidget()
    }
}
