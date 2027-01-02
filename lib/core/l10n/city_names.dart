String localizedCity(String? name, bool arabic) {
  String bi(String ar, String en) => arabic ? ar : en;
  final value = name?.trim() ?? '';

  return switch (value.toLowerCase()) {
    'عمان' || 'عمّان' || 'amman' => bi('عمّان', 'Amman'),

    'إربد' || 'اربد' || 'irbid' => bi('إربد', 'Irbid'),

    'الزرقاء' || 'zarqa' => bi('الزرقاء', 'Zarqa'),

    'السلط' || 'salt' => bi('السلط', 'Salt'),

    'مادبا' || 'مأدبا' || 'madaba' => bi('مادبا', 'Madaba'),

    'المفرق' || 'mafraq' => bi('المفرق', 'Mafraq'),

    'جرش' || 'jerash' => bi('جرش', 'Jerash'),

    'عجلون' || 'ajloun' => bi('عجلون', 'Ajloun'),

    'الكرك' || 'karak' => bi('الكرك', 'Karak'),

    'الطفيلة' || 'tafilah' => bi('الطفيلة', 'Tafilah'),

    'معان' || 'maan' || "ma'an" => bi('معان', "Ma'an"),

    'العقبة' || 'aqaba' => bi('العقبة', 'Aqaba'),

    _ => value,
  };
}

String normalizeSearch(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[ً-ْـ]'), '')
    .replaceAll(RegExp('[إأآ]'), 'ا');

bool matchesCity(String city, String query) {
  final key = normalizeSearch(query);
  return key.isEmpty ||
      normalizeSearch(localizedCity(city, true)).contains(key) ||
      normalizeSearch(localizedCity(city, false)).contains(key);
}
