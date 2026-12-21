import 'package:flutter/material.dart';

import '../../../models/report_categories.dart';

class EmployeeReportEditingPanel extends StatefulWidget {
  final String initialCategory;
  final String initialPriority;
  final bool allowCategoryEditing;

  final Future<void> Function({
    required String category,
    required String priority,
  })
  onSave;

  const EmployeeReportEditingPanel({
    super.key,
    required this.initialCategory,
    required this.initialPriority,
    required this.onSave,
    this.allowCategoryEditing = true,
  });

  @override
  State<EmployeeReportEditingPanel> createState() =>
      _EmployeeReportEditingPanelState();
}

class _EmployeeReportEditingPanelState
    extends State<EmployeeReportEditingPanel> {
  late final TextEditingController _categoryController;
  late String _selectedPriority;

  bool _isSaving = false;

  static const List<String> _priorities = ['low', 'medium', 'high'];

  @override
  void initState() {
    super.initState();

    _categoryController = TextEditingController(text: widget.initialCategory);

    final priority = widget.initialPriority.toLowerCase();

    _selectedPriority = _priorities.contains(priority) ? priority : 'medium';
  }

  @override
  void dispose() {
    _categoryController.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (_isSaving) return;
    final category = _categoryController.text.trim();

    if (widget.allowCategoryEditing && category.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('اختر تصنيفًا أولًا.')));
      return;
    }

    setState(() => _isSaving = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Confirm Changes'),
            content: const Text('Are you sure you want to save these changes?'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                },
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('Confirm'),
              ),
            ],
          );
        },
      );

      if (confirmed != true || !mounted) return;

      await widget.onSave(category: category, priority: _selectedPriority);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Changes saved successfully.')),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّر حفظ التعديلات. تحقق من الاتصال والصلاحيات.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.allowCategoryEditing
                  ? 'Employee Report Editing'
                  : 'Report Priority Editing',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),

            if (widget.allowCategoryEditing)
              TextField(
                key: const PageStorageKey('editable-category-field'),
                controller: _categoryController,
                decoration: const InputDecoration(
                  labelText: 'Official Category',
                  border: OutlineInputBorder(),
                ),
              )
            else
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Official Category',
                  border: OutlineInputBorder(),

                  suffixIcon: Icon(Icons.lock_outline),
                ),
                child: Text(
                  widget.initialCategory.isEmpty
                      ? 'لم يُعتمد تصنيف بعد'
                      : ReportCategories.label(widget.initialCategory),
                ),
              ),

            const SizedBox(height: 16),

            DropdownButtonFormField<String>(
              initialValue: _selectedPriority,
              decoration: const InputDecoration(
                labelText: 'Priority',
                border: OutlineInputBorder(),
              ),
              items: _priorities.map((priority) {
                return DropdownMenuItem(
                  value: priority,
                  child: Text(priority.toUpperCase()),
                );
              }).toList(),
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() {
                          _selectedPriority = value;
                        });
                      }
                    },
            ),

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _saveChanges,
                child: _isSaving
                    ? const CircularProgressIndicator()
                    : const Text('Save Changes'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
