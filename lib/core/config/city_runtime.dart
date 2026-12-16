// Explicit coordinated city cutover. Default builds retain legacy behavior
// until the team deploys the matching rules and verifies existing data.
class CityRuntime {
  // Shared backend configuration. Never store API secrets here.
  static const apiBaseUrl = String.fromEnvironment('RASD_API_URL');

  static const productionProjectId = 'rasd-5896e';
  static const emulatorProjectId = 'demo-rasd';

  static const expectedProjectId = useEmulators
      ? emulatorProjectId
      : productionProjectId;

  static const realSubmissionEnabled =
      city && bool.fromEnvironment('ENABLE_REAL_SUBMISSION');

  static const employeeOperationsApiEnabled =
      operations && bool.fromEnvironment('ENABLE_EMPLOYEE_OPERATIONS_API');

  static const correctionApiEnabled =
      corrections && bool.fromEnvironment('ENABLE_CORRECTION_IMAGE_API');

  static const localSubmissionEnabled =
      useEmulators &&
      city &&
      bool.fromEnvironment('ENABLE_LOCAL_SUBMISSION_PREVIEW');

  static const useEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  static const cutover = bool.fromEnvironment('ENABLE_CITY_ARCHITECTURE');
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

  static bool allowsProject(String projectId) =>
      operations && projectId == expectedProjectId;

  static bool validCutoverProject(String projectId) =>
      !cutover || projectId == expectedProjectId;
}
