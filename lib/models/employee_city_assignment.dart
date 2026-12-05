/// Employee city metadata. This is not a server authorization decision.
class EmployeeCityAssignment {
  final String cityId;
  final String cityName;

  const EmployeeCityAssignment._(this.cityId, this.cityName);

  static String requireCityId(Object? value) {
    if (value is! String || value.isEmpty || value.trim() != value) {
      throw ArgumentError('A valid city ID is required.');
    }
    return value;
  }

  factory EmployeeCityAssignment.fromMap(Map<String, dynamic> data) {
    if (data['role'] != 'employee' || data['accountStatus'] != 'active') {
      throw StateError('Active employee profile required.');
    }
    final id = requireCityId(data['cityId']);
    final name = data['cityName'];
    // Name is optional on employee records; display the ID if absent.
    // No geographic assignment is inferred from a display name.
    return EmployeeCityAssignment._(
      id,
      name is String && name.trim().isNotEmpty ? name.trim() : id,
    );
  }
}
