import Foundation
import XCTest
@testable import Homeframe

final class HueBridgeTests: XCTestCase {
    func testVerifiedEmptySnapshotIsAValidAuthoritativeResult() throws {
        let snapshot = try JSONDecoder().decode(
            HueSceneSnapshot.self,
            from: Data(#"{"status":"verified","scenes":[]}"#.utf8)
        )

        XCTAssertEqual(snapshot.status, .verified)
        XCTAssertEqual(snapshot.scenes, [])
    }

    func testSceneDecodesStableGroupIdentityAlongsideDisplayName() throws {
        let snapshot = try JSONDecoder().decode(
            HueSceneSnapshot.self,
            from: Data(
                #"{"status":"verified","scenes":[{"id":"scene-1","name":"Aurora","group_id":"room-1","group_type":"room","room_name":"Computer","accents":[]}]}"#.utf8
            )
        )

        let scene = try XCTUnwrap(snapshot.scenes.first)
        XCTAssertEqual(scene.groupID, "room-1")
        XCTAssertEqual(scene.groupType, "room")
        XCTAssertEqual(scene.roomName, "Computer")
    }

    func testUnknownSnapshotStatusCannotMasqueradeAsVerified() {
        XCTAssertThrowsError(
            try JSONDecoder().decode(
                HueSceneSnapshot.self,
                from: Data(#"{"status":"cached","scenes":[]}"#.utf8)
            )
        )
    }

    func testBridgeFailureCategoriesRemainSemanticallyDistinct() {
        XCTAssertTrue(HueBridgeError.fromBridgeMessage(
            "HueTransientError: local network unavailable"
        ).isTransient)
        XCTAssertEqual(
            HueBridgeError.fromBridgeMessage("HueAuthenticationError: rejected"),
            .authentication("rejected")
        )
        XCTAssertEqual(
            HueBridgeError.fromBridgeMessage("HueCertificateError: identity changed"),
            .certificate("identity changed")
        )
        XCTAssertEqual(
            HueBridgeError.fromBridgeMessage("HuePermanentError: malformed response"),
            .permanent("malformed response")
        )
        XCTAssertEqual(
            HueBridgeError.fromBridgeMessage("HuePermanentError: resource unavailable in this API version"),
            .permanent("resource unavailable in this API version")
        )
    }

    func testNativeTransportFailureIsRetryableWithoutLocalizedStringMatching() {
        let error = NativeIntegrationError.transport("local network unavailable")
        XCTAssertEqual(
            HueBridgeError.from(error),
            .transient(error.localizedDescription)
        )
    }

    func testTransientFailureRetriesThenMarksVerifiedCacheStale() {
        let error = HueBridgeError.transient("offline")
        XCTAssertEqual(
            HueRefreshPolicy.disposition(
                for: error,
                completedRetryAttempts: 0,
                hasVerifiedCache: true
            ),
            .retry(attempt: 1)
        )
        XCTAssertEqual(
            HueRefreshPolicy.disposition(
                for: error,
                completedRetryAttempts: HueRefreshPolicy.maximumRetryAttempts,
                hasVerifiedCache: true
            ),
            .stale
        )
        XCTAssertEqual(
            HueRefreshPolicy.disposition(
                for: error,
                completedRetryAttempts: HueRefreshPolicy.maximumRetryAttempts,
                hasVerifiedCache: false
            ),
            .failed
        )
    }

    func testVerifiedEmptySnapshotStillCountsAsRecoverableCache() throws {
        let snapshot = try JSONDecoder().decode(
            HueSceneSnapshot.self,
            from: Data(#"{"status":"verified","scenes":[]}"#.utf8)
        )

        XCTAssertTrue(snapshot.scenes.isEmpty)
        XCTAssertEqual(
            HueRefreshPolicy.disposition(
                for: .transient("offline"),
                completedRetryAttempts: HueRefreshPolicy.maximumRetryAttempts,
                // Validity comes from the verified envelope, not item count.
                hasVerifiedCache: snapshot.status == .verified
            ),
            .stale
        )
    }

    func testPermanentFailureNeverRetriesEvenWithVerifiedCache() {
        XCTAssertEqual(
            HueRefreshPolicy.disposition(
                for: .authentication("rejected"),
                completedRetryAttempts: 0,
                hasVerifiedCache: true
            ),
            .failed
        )
    }

    func testNewGenerationMakesLateRefreshResultHarmless() {
        var generation = HueRefreshGeneration()
        let oldRequest = generation.begin()
        let currentRequest = generation.begin()

        XCTAssertFalse(generation.accepts(oldRequest))
        XCTAssertTrue(generation.accepts(currentRequest))
    }
}
