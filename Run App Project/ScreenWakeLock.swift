import Foundation

#if os(iOS)
import UIKit
#elseif os(macOS)
import IOKit.pwr_mgt
#endif

enum ScreenWakeLock {
    #if os(macOS)
    private static var assertionID: IOPMAssertionID = 0
    private static var isHoldingAssertion = false
    #endif

    static func setEnabled(_ enabled: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = enabled
        #elseif os(macOS)
        if enabled {
            guard !isHoldingAssertion else { return }
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypeNoDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "RUN FUN is running" as CFString,
                &assertionID
            )
            isHoldingAssertion = result == kIOReturnSuccess
        } else if isHoldingAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isHoldingAssertion = false
        }
        #endif
    }
}
