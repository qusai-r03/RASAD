// RASD shared application configuration.
// API credentials must remain on the backend.

class CityRuntime {
  // Enable backend sessions with the coordinated backend configuration.
  static const sessionApiEnabled =
      hostedBackendConfigured ||
      (cutover && (useEmulators || apiBaseUrl != ''));

  static const productionProjectId = 'rasd-5896e';
  static const emulatorProjectId = 'demo-rasd';

  // Shared RASD HTTPS backend.
  static const hostedBackendUrl = 'https://rasd-backend-j22d.onrender.com';

  static const useEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');

  static const apiBaseUrl = String.fromEnvironment(
    'RASD_API_URL',
    defaultValue: hostedBackendUrl,
  );

  static const expectedProjectId = useEmulators
      ? emulatorProjectId
      : productionProjectId;

  static const hostedBackendConfigured =
      !useEmulators && hostedBackendUrl != '';

  static const cutover = bool.fromEnvironment(
    'ENABLE_CITY_ARCHITECTURE',
    defaultValue: hostedBackendConfigured,
  );

  static const preview =
      useEmulators && bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW');

  static const city = cutover || preview;

  static const operations =
      cutover ||
      (preview && bool.fromEnvironment('ENABLE_CITY_OPERATIONS_PREVIEW'));

  static const review =
      cutover ||
      (operations && bool.fromEnvironment('ENABLE_ATOMIC_REVIEW_PREVIEW'));

  static const edits =
      cutover ||
      (operations && bool.fromEnvironment('ENABLE_ATOMIC_EDITS_PREVIEW'));

  static const location =
      cutover ||
      (operations && bool.fromEnvironment('ENABLE_LOCATION_PROPOSALS_PREVIEW'));

  static const corrections =
      cutover ||
      (operations &&
          bool.fromEnvironment('ENABLE_CORRECTION_DECISIONS_PREVIEW'));

  static const realSubmissionEnabled =
      city &&
      bool.fromEnvironment(
        'ENABLE_REAL_SUBMISSION',
        defaultValue: hostedBackendConfigured,
      );

  // Explicit opt-in until the hosted prediction endpoint is accepted.
  static const aiPredictionEnabled =
      realSubmissionEnabled && bool.fromEnvironment('ENABLE_AI_PREDICTION');

  static const employeeOperationsApiEnabled =
      operations &&
      bool.fromEnvironment(
        'ENABLE_EMPLOYEE_OPERATIONS_API',
        defaultValue: hostedBackendConfigured,
      );

  static const correctionApiEnabled =
      corrections &&
      bool.fromEnvironment(
        'ENABLE_CORRECTION_IMAGE_API',
        defaultValue: hostedBackendConfigured,
      );

  static const localSubmissionEnabled =
      useEmulators &&
      city &&
      bool.fromEnvironment('ENABLE_LOCAL_SUBMISSION_PREVIEW');

  // Direct classification writes remain emulator-only.
  static const classificationWritesEnabled =
      useEmulators && bool.fromEnvironment('ENABLE_CLASSIFICATION_WRITES');

  static const week4ReviewPreview = bool.fromEnvironment(
    'ENABLE_WEEK4_REVIEW_PREVIEW',
  );

  static bool allowsProject(String projectId) =>
      operations && projectId == expectedProjectId;

  static bool validCutoverProject(String projectId) =>
      !cutover || projectId == expectedProjectId;

  static bool isValidBackendUrl(String value) {
    final uri = Uri.tryParse(value);

    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }
}
