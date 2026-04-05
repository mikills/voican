import Foundation
import ServiceManagement

protocol LaunchAtLoginControlling: AnyObject {
    func setEnabled(_ enabled: Bool) throws
}

final class LaunchAtLoginService: LaunchAtLoginControlling {
    func setEnabled(_ enabled: Bool) throws {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            throw AppFailure.launchAtLoginFailed(FailureDetails(error.localizedDescription))
        }
    }

}
