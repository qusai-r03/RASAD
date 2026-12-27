import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi('اختر تصنيفًا أولًا.', 'Select a category first.'),
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(context.bi('تأكيد التعديلات', 'Confirm Changes')),
            content: Text(
              context.bi(
                'هل أنت متأكد من حفظ هذه التعديلات؟',
                'Are you sure you want to save these changes?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                },
                child: Text(context.bi('إلغاء', 'Cancel')),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(dialogContext, true);
                },
                child: Text(context.bi('تأكيد', 'Confirm')),
              ),
            ],
          );
        },
      );

      if (confirmed != true || !mounted) return;

      await widget.onSave(category: category, priority: _selectedPriority);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'تم حفظ التعديلات بنجاح.',
              'Changes saved successfully.',
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'تعذّر حفظ التعديلات. تحقق من الاتصال والصلاحيات.',
              'Unable to save changes. Check connection and permissions.',
            ),
          ),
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
                  ? context.bi('تعديل البلاغ', 'Employee Report Editing')
                  : context.bi(
                      'تعديل أولوية البلاغ',
                      'Report Priority Editing',
                    ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),

            if (widget.allowCategoryEditing)
              TextField(
                key: const PageStorageKey('editable-category-field'),
                controller: _categoryController,
                decoration: InputDecoration(
                  labelText: context.bi('التصنيف الرسمي', 'Official Category'),
                  border: const OutlineInputBorder(),
                ),
              )
            else
              InputDecorator(
                decoration: InputDecoration(
                  labelText: context.bi('التصنيف الرسمي', 'Official Category'),
                  border: const OutlineInputBorder(),

                  suffixIcon: const Icon(Icons.lock_outline),
                ),
                child: Text(
                  widget.initialCategory.isEmpty
                      ? context.bi(
                          'لم يُعتمد تصنيف بعد',
                          'No official category yet',
                        )
                      : context.categoryLabel(widget.initialCategory),
                ),
              ),

            const SizedBox(height: 16),

            DropdownButtonFormField<String>(
              initialValue: _selectedPriority,
              decoration: InputDecoration(
                labelText: context.bi('الأولوية', 'Priority'),
                border: const OutlineInputBorder(),
              ),
              items: _priorities.map((priority) {
                return DropdownMenuItem(
                  value: priority,
                  child: Text(
                    context.bi(switch (priority) {
                      'high' => 'عالية',
                      'medium' => 'متوسطة',
                      'low' => 'منخفضة',
                      _ => priority,
                    }, priority.toUpperCase()),
                  ),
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
                    : Text(context.bi('حفظ التعديلات', 'Save Changes')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
