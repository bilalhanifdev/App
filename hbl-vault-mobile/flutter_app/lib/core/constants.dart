// lib/core/constants.dart
// All configurable constants — mirrors the API contract exactly.

class AppConstants {
  // API
  static const String mobileBasePath = '/api/v1/mobile';
  static const String authBasePath = '/api/v1/mobile/auth';
  static const int timeoutSeconds = 15;

  // Secure storage keys
  static const String keyAccessToken = 'hbl_access_token';
  static const String keyRefreshToken = 'hbl_refresh_token';
  static const String keyUser = 'hbl_user';
  static const String keyDeviceId = 'hbl_device_id';

  // Auth error codes
  static const String tokenExpired = 'TOKEN_EXPIRED';
  static const String sessionRevoked = 'SESSION_REVOKED';
  static const String accessBlocked = 'ACCESS_BLOCKED';

  // Inactivity lock: 5 minutes
  static const int inactivityTimeoutMs = 5 * 60 * 1000;

  // My Files overdue threshold: 4 hours
  static const int overdueThresholdMs = 4 * 60 * 60 * 1000;

  // Scan duplicate guard: 5 seconds
  static const int scanDuplicateWindowMs = 5000;

  // Search minimum characters
  static const int searchMinChars = 4;
  static const int searchDebounceMs = 300;

  // Roles (exact strings from backend)
  static const String roleRetrievalStaff = 'retrieval_staff';
  static const String roleIntakeOfficer = 'intake_officer';
  static const String roleHead = 'dgm';

  // Vault statuses
  static const String statusInVault = 'in_vault';
  static const String statusCheckedOut = 'checked_out';
  static const String statusAwaitingVault = 'awaiting_vault';

  // Scan types
  static const String scanEntry = 'ENTRY';
  static const String scanExit = 'EXIT';
}
