// Explicit coordinated city cutover. Default builds retain legacy behavior
// until the team deploys the matching rules and verifies existing data.
class CityRuntime {
  static const useEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  static const cutover = bool.fromEnvironment('ENABLE_CITY_ARCHITECTURE');
  static const preview = useEmulators &&
      bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW');
  static const city = cutover || preview;
  static const operations = cutover || (preview &&
      bool.fromEnvironment('ENABLE_CITY_OPERATIONS_PREVIEW'));
  static const review = cutover || (operations &&
      bool.fromEnvironment('ENABLE_ATOMIC_REVIEW_PREVIEW'));
  static const edits = cutover || (operations &&
      bool.fromEnvironment('ENABLE_ATOMIC_EDITS_PREVIEW'));
  static const location = cutover || (operations &&
      bool.fromEnvironment('ENABLE_LOCATION_PROPOSALS_PREVIEW'));
  static const corrections = cutover || (operations &&
      bool.fromEnvironment('ENABLE_CORRECTION_DECISIONS_PREVIEW'));

  static bool allowsProject(String projectId) =>
      operations && projectId == (useEmulators ? 'demo-rasd' : 'rasd-5896e');

  static bool validCutoverProject(String projectId) =>
      !cutover || projectId == (useEmulators ? 'demo-rasd' : 'rasd-5896e');
}
