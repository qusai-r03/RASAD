import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

import '../logic/complaint_review_draft.dart';

/// Keeps the original GPS coordinates separate from the proposed correction.
/// The caller must authorize and persist corrections through a trusted backend.
class LocationCorrectionForm extends StatefulWidget {
  final bool isPreview;
  final double originalLatitude;
  final double originalLongitude;
  final Future<void> Function(ComplaintLocationCorrectionDraft) onSubmit;

  const LocationCorrectionForm({
    super.key,
    required this.originalLatitude,
    required this.originalLongitude,
    required this.onSubmit,
    this.isPreview = true,
  });

  @override
  State<LocationCorrectionForm> createState() => _LocationCorrectionFormState();
}

class _LocationCorrectionFormState extends State<LocationCorrectionForm> {
  late final TextEditingController _latitude;
  late final TextEditingController _longitude;
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _latitude = TextEditingController(text: widget.originalLatitude.toString());
    _longitude = TextEditingController(
      text: widget.originalLongitude.toString(),
    );
  }

  @override
  void dispose() {
    _latitude.dispose();
    _longitude.dispose();
    _reason.dispose();
    super.dispose();
  }

  String? _coordinateError(String? input, double min, double max) {
    final number = double.tryParse(input?.trim() ?? '');
    if (number == null || !number.isFinite || number < min || number > max) {
      return context.bi(
        'أدخل إحداثيات صحيحة ($min إلى $max).',
        'Enter a valid coordinate ($min to $max).',
      );
    }
    return null;
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final draft = ComplaintLocationCorrectionDraft(
      latitude: double.parse(_latitude.text.trim()),
      longitude: double.parse(_longitude.text.trim()),
      reason: _reason.text.trim(),
    );
    final errors = draft.validate();
    if (draft.latitude == widget.originalLatitude &&
        draft.longitude == widget.originalLongitude) {
      errors.add(
        context.bi(
          'غيّر إحداثياً واحداً على الأقل.',
          'Change at least one coordinate.',
        ),
      );
    }
    if (errors.isNotEmpty) {
      setState(() => _error = errors.join('\n'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            context.bi('تأكيد تصحيح الموقع', 'Confirm location correction'),
          ),
          content: SingleChildScrollView(
            child: Text(
              '${context.bi("الموقع الأصلي:", "Original:")} ${widget.originalLatitude}, ${widget.originalLongitude}\n'
              '${context.bi("الموقع المقترح:", "Proposed:")} ${draft.latitude}, ${draft.longitude}\n'
              '${context.bi("السبب:", "Reason:")} ${draft.reason}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.bi('إلغاء', 'Cancel')),
            ),
            ElevatedButton(
              key: const Key('confirm-location'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.bi('تأكيد', 'Confirm')),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() => _saving = true);
      await widget.onSubmit(draft);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isPreview
                ? context.bi(
                    'تم تسجيل تصحيح الموقع محلياً.',
                    'Location correction recorded locally.',
                  )
                : context.bi(
                    'تم حفظ الاقتراح بانتظار التحقق الجغرافي.',
                    'Proposal saved — pending geographic validation.',
                  ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = context.bi(
            'تعذّر حفظ اقتراح الموقع. تحقق من الإحداثيات والاتصال.',
            'Unable to save location proposal. Check coordinates and connection.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.bi(
                'تصحيح الموقع من الموظف',
                'Employee Location Correction',
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text(
              widget.isPreview
                  ? context.bi(
                      'معاينة فقط دون تغيير الموقع الأصلي.',
                      'Preview only — original GPS is unchanged.',
                    )
                  : context.bi(
                      'يتم إرسال اقتراح للتحقق الجغرافي دون تغيير الموقع الأصلي.',
                      'Demo only — submit a proposal for geographic validation. Original GPS is unchanged.',
                    ),
            ),
            Text(
              context.bi(
                'خط العرض الأصلي: ${widget.originalLatitude}',
                'Original latitude: ${widget.originalLatitude}',
              ),
            ),
            Text(
              context.bi(
                'خط الطول الأصلي: ${widget.originalLongitude}',
                'Original longitude: ${widget.originalLongitude}',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('corrected-latitude'),
              controller: _latitude,
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: context.bi('خط العرض المصحح', 'Corrected latitude'),
              ),
              validator: (value) => _coordinateError(value, -90, 90),
            ),
            TextFormField(
              key: const Key('corrected-longitude'),
              controller: _longitude,
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: context.bi('خط الطول المصحح', 'Corrected longitude'),
              ),
              validator: (value) => _coordinateError(value, -180, 180),
            ),
            TextFormField(
              key: const Key('location-reason'),
              controller: _reason,
              enabled: !_busy,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                labelText: context.bi('سبب التصحيح', 'Correction reason'),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? context.bi(
                      'أدخل سبب التصحيح.',
                      'Enter a correction reason.',
                    )
                  : null,
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            ElevatedButton(
              key: const Key('submit-location'),
              onPressed: _busy ? null : _submit,
              child: Text(
                context.bi('مراجعة تصحيح الموقع', 'Review location correction'),
              ),
            ),
            if (_saving) const LinearProgressIndicator(),
          ],
        ),
      ),
    ),
  );
}
