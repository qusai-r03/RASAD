import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'location_confirmation_screen.dart';

import '../../../models/report_categories.dart';

class CategoryConfirmationScreen extends StatefulWidget {
  final XFile image;
  final Uint8List previewBytes;
  final String description;

  const CategoryConfirmationScreen({
    super.key,
    required this.image,
    required this.previewBytes,
    required this.description,
  });

  @override
  State<CategoryConfirmationScreen> createState() =>
      _CategoryConfirmationScreenState();
}

class _CategoryConfirmationScreenState
    extends State<CategoryConfirmationScreen> {
  static const Color primaryBlue = Color(0xFF123B5D);
  static const Color buttonBlue = Color(0xFF0057C8);

  String? selectedCategory;
  static const categories = ReportCategories.current;

  void _showCategoryPicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'تعديل تصنيف المشكلة',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: primaryBlue,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'اختر التصنيف المناسب للمشكلة',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  ...categories.map(
                    (category) => ListTile(
                      title: Text(ReportCategories.label(category)),
                      trailing: Icon(ReportCategories.icon(category)),
                      leading: Icon(
                        selectedCategory == category
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: buttonBlue,
                      ),
                      onTap: () {
                        setState(() {
                          selectedCategory = category;
                        });

                        Navigator.pop(sheetContext);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Navigate to Location Confirmation
  void _nextStep() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => LocationConfirmationScreen(
          image: widget.image,
          description: widget.description,
          category: selectedCategory!,
          severity: 'unknown',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: const Text('مراجعة التصنيف'),
          centerTitle: true,
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Captured Image
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.memory(
                        widget.previewBytes,
                        height: 230,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            height: 230,
                            color: Colors.white,
                            child: const Center(child: Text('تعذر عرض الصورة')),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 20),

                    Text(
                      selectedCategory == null
                          ? 'اختر تصنيف المشكلة للمتابعة'
                          : ReportCategories.label(selectedCategory),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: primaryBlue,
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Edit Category Button
                    OutlinedButton.icon(
                      onPressed: _showCategoryPicker,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text(
                        'اختيار التصنيف',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: buttonBlue,
                        side: const BorderSide(color: buttonBlue, width: 1.5),
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),

                    const SizedBox(height: 25),

                    // Next Button
                    SizedBox(
                      height: 55,
                      child: ElevatedButton(
                        onPressed: selectedCategory == null ? null : _nextStep,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: buttonBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'التالي',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    const Text(
                      'سيتم تأكيد الموقع تلقائيًا قبل إرسال البلاغ.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),

                    const SizedBox(height: 8),

                    const Text(
                      'التصنيف يدوي حالياً.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
