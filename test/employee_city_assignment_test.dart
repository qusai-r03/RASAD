import 'package:city_issue_reporter/models/employee_city_assignment.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> profile(Object? cityId, {Object? name = 'Amman'}) => {
  'role': 'employee',
  'accountStatus': 'active',
  'cityId': cityId,
  'cityName': name,
  'municipalityId': 'legacy-amman',
};

void main() {
  test('reads employee city ID and display name together', () {
    final city = EmployeeCityAssignment.fromMap(profile('amman'));
    expect(city.cityId, 'amman');
    expect(city.cityName, 'Amman');
  });
  test('uses ID as display label when optional city name is missing', () {
    for (final name in [null, '', '   ', 42]) {
      final city = EmployeeCityAssignment.fromMap(profile('amman', name: name));
      expect(city.cityName, 'amman');
    }
  });
  test('trims display name only', () {
    expect(EmployeeCityAssignment.fromMap(profile('amman', name: ' Amman ')).cityName, 'Amman');
  });
  test('invalid city IDs are rejected', () {
    for (final id in [null, '', '   ', ' amman ', 42, true]) {
      expect(() => EmployeeCityAssignment.requireCityId(id), throwsArgumentError);
    }
  });
  test('legacy municipality does not supply city assignment', () {
    final data = profile(null)..remove('cityId');
    expect(() => EmployeeCityAssignment.fromMap(data), throwsArgumentError);
  });
  test('suspended employee cannot obtain assignment', () {
    final data = profile('amman')..['accountStatus'] = 'suspended';
    expect(() => EmployeeCityAssignment.fromMap(data), throwsStateError);
  });
  test('nonemployee or incomplete profile is rejected', () {
    final data = profile('amman')..['role'] = 'citizen';
    expect(() => EmployeeCityAssignment.fromMap(data), throwsStateError);
    data.remove('role');
    expect(() => EmployeeCityAssignment.fromMap(data), throwsStateError);
  });
}
