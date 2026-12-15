import test = require("node:test");
import assert = require("node:assert/strict");
import {
  isInvalidFcmTokenError,
  isTransientFcmError,
  isUserAuthorizedForOrg,
  isValidFcmToken,
  resolveChannelId,
  resolveTargetLink,
} from "../services/fcmService";

test("isValidFcmToken accepts valid tokens and rejects blank/malformed tokens", () => {
  assert.equal(isValidFcmToken(""), false);
  assert.equal(isValidFcmToken("short"), false);
  assert.equal(isValidFcmToken("token with spaces 1234567890"), false);
  assert.equal(isValidFcmToken(null), false);
  assert.equal(
    isValidFcmToken("fcm_token_example_1234567890_abcdef"),
    true
  );
});

test("FCM error classifiers distinguish invalid tokens vs transient retryable errors", () => {
  assert.equal(
    isInvalidFcmTokenError("messaging/registration-token-not-registered"),
    true
  );
  assert.equal(
    isInvalidFcmTokenError("messaging/invalid-registration-token"),
    true
  );
  assert.equal(isInvalidFcmTokenError("messaging/internal-error"), false);

  assert.equal(isTransientFcmError("messaging/internal-error"), true);
  assert.equal(isTransientFcmError("messaging/server-unavailable"), true);
  assert.equal(
    isTransientFcmError("messaging/registration-token-not-registered"),
    false
  );
});

test("resolveChannelId and resolveTargetLink map event types and deep links cleanly", () => {
  assert.equal(resolveChannelId("new_meeting_created"), "smartmeet_meetings");
  assert.equal(resolveChannelId("visit_completed"), "smartmeet_visits");
  assert.equal(resolveChannelId("visit_selfie_uploaded"), "smartmeet_visits");
  assert.equal(resolveChannelId("visit_location_captured"), "smartmeet_visits");
  assert.equal(resolveChannelId("visit_approved"), "smartmeet_visits");
  assert.equal(resolveChannelId("followup_reminder"), "smartmeet_followups");
  assert.equal(resolveChannelId("cancelled_meeting"), "smartmeet_meetings");
  assert.equal(resolveChannelId("admin_announcement"), "smartmeet_system");
  assert.equal(resolveChannelId("unknown"), "smartmeet_reminders");

  assert.equal(
    resolveTargetLink({ visitId: "v_1", meetingId: "m_1" }),
    "/visits/v_1"
  );
  assert.equal(resolveTargetLink({ meetingId: "m_1" }), "/meetings/m_1");
  assert.equal(resolveTargetLink({ followupId: "f_1" }), "/followups");
  assert.equal(
    resolveTargetLink({ type: "admin_announcement", action: "open_notifications" }),
    "/notifications"
  );
  assert.equal(resolveTargetLink({}), "/");
});

test("isUserAuthorizedForOrg enforces strict company isolation", () => {
  assert.equal(
    isUserAuthorizedForOrg({ companyId: "comp_a", isActive: true }, "comp_a", false),
    true
  );
  assert.equal(
    isUserAuthorizedForOrg({ companyId: "comp_b", isActive: true }, "comp_a", false),
    false
  );
  assert.equal(
    isUserAuthorizedForOrg({ companyId: "comp_a", isActive: false }, "comp_a", false),
    false
  );
  assert.equal(
    isUserAuthorizedForOrg({ companyId: "comp_b", isActive: true }, "comp_a", true),
    true
  );
});
