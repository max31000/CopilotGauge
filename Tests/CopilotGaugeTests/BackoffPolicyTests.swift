import Testing
@testable import CopilotGauge

@Test func backoffNormalIntervalWhenNoFailures() {
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 0) == BackoffPolicy.normalInterval)
}

@Test func backoffEscalatesOneTwoFourEightSixteenMinutes() {
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 1) == 60)
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 2) == 120)
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 3) == 240)
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 4) == 480)
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 5) == 960)
}

@Test func backoffCapsAtSixteenMinutes() {
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 6) == 960)
    #expect(BackoffPolicy.delay(afterConsecutiveFailures: 100) == 960)
}
