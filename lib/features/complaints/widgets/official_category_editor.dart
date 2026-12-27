import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

class OfficialCategoryEditor extends StatefulWidget {
  final String? initialCategory;
  final List<String> categories;
  final Future<void> Function(String category) onCategoryChanged;
  final bool isPreview;

  const OfficialCategoryEditor({
    super.key,
    this.initialCategory,
    required this.categories,
    required this.onCategoryChanged,
    this.isPreview = true,
  });

  @override
  State<OfficialCategoryEditor> createState() => _OfficialCategoryEditorState();
}

class _OfficialCategoryEditorState extends State<OfficialCategoryEditor> {
  String? _selectedCategory;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();

    _selectedCategory = widget.categories.contains(widget.initialCategory)
        ? widget.initialCategory
        : null;
  }

  @override
  void didUpdateWidget(covariant OfficialCategoryEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialCategory != widget.initialCategory) {
      _selectedCategory = widget.categories.contains(widget.initialCategory)
          ? widget.initialCategory
          : null;
    }
  }

  Future<void> _confirmCategory() async {
    if (_isSaving) return;

    final category = _selectedCategory;

    if (category == null || !widget.categories.contains(category)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'يرجى اختيار تصنيف صحيح.',
              'Please select a valid category.',
            ),
          ),
        ),
      );

      return;
    }

    if (category == widget.initialCategory) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'لم يتم تغيير التصنيف.',
              'The category has not changed.',
            ),
          ),
        ),
      );

      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          context.bi('تأكيد التصنيف الرسمي', 'Confirm Official Category'),
        ),
        content: Text(
          context.bi(
            'هل تريد اعتماد التصنيف "${context.categoryLabel(category)}"؟',
            'Set the official category to "${context.categoryLabel(category)}"?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.bi('إلغاء', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.bi('تأكيد', 'Confirm')),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true || _isSaving) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await widget.onCategoryChanged(category);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isPreview
                ? context.bi(
                    'تم تأكيد التصنيف محلياً.',
                    'Category confirmed locally.',
                  )
                : context.bi(
                    'تم تحديث التصنيف الرسمي بنجاح.',
                    'Official category updated successfully.',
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
              'تعذّر تحديث التصنيف الرسمي. تحقق من الصلاحيات والاتصال.',
              'Unable to update the official category. Check permissions and connection.',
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
              context.bi(
                'تصحيح التصنيف الرسمي',
                'Official Category Correction',
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            if (widget.isPreview) ...[
              const SizedBox(height: 8),

              Text(
                context.bi(
                  'معاينة فقط دون تحديث Firebase.',
                  'Preview only - no Firebase updates.',
                ),
                style: const TextStyle(color: Colors.orange),
              ),
            ],

            const SizedBox(height: 16),

            DropdownButtonFormField<String>(
              key: ValueKey(widget.initialCategory),
              isExpanded: true,
              initialValue: _selectedCategory,
              decoration: InputDecoration(
                labelText: context.bi(
                  'اختر التصنيف الرسمي',
                  'Select Official Category',
                ),
                border: const OutlineInputBorder(),
              ),
              items: widget.categories.map((category) {
                return DropdownMenuItem(
                  value: category,
                  child: Text(context.categoryLabel(category)),
                );
              }).toList(),
              onChanged: _isSaving
                  ? null
                  : (value) {
                      setState(() {
                        _selectedCategory = value;
                      });
                    },
            ),

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _confirmCategory,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(
                  _isSaving
                      ? context.bi('جاري الحفظ...', 'Saving...')
                      : context.bi('تأكيد التصنيف', 'Confirm Category'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
