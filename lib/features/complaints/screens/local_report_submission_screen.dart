import '../../../core/l10n/ui_language.dart';
import '../../../models/report_categories.dart';

import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../../../core/services/local_report_submission_service.dart';

class LocalReportSubmissionScreen extends StatefulWidget {
  const LocalReportSubmissionScreen({super.key});
  @override
  State<LocalReportSubmissionScreen> createState() =>
      _LocalReportSubmissionScreenState();
}

class _LocalReportSubmissionScreenState
    extends State<LocalReportSubmissionScreen> {
  final _form = GlobalKey<FormState>();
  final _description = TextEditingController();
  final _latitude = TextEditingController(text: '31.95');
  final _longitude = TextEditingController(text: '35.91');
  String _category = 'pothole';
  bool _busy = false;
  String? _error;
  static final _image = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAGAAAABACAIAAABqVuVZAAABOElEQVR4nO3ZQW7CQBAFUUAcNYKjZMMmyyAOy8ISipLYhaB/j0FVa3APT4PB9vbz9LWx+XajF7D2BIIEggSCBIIEggSCBIIEggSCBIIEggSCBIIEggSCBIIEgvZjx1/O3/e87ONwTK9krgFAd6LMvaUZqw/oAZfl4/RIdQBV0fx72DRTFihE83dEjin4K9ag0zArBdSpE50YAerXyc2tBxqlE5peDDRWJ7EGLzWgSqA1bJ+pwpW4gyCBIIEggaBKoIF3bX5VuBJ3EFQMtIZNVLuG+h001qh8euQrNsooMTd1Duo3Ck0MnqQ7jXKzsrdcp3VHr9Fe+570VIjpfZ5qTN0+z5NSb/tc7NbPT+iTVWgNfyyX81IDEggSCBIIEggSCBIIEggSCBIIEggSCBIIEggSCBIIEgi6ArpCTmm0PNS1AAAAAElFTkSuQmCC',
  );

  @override
  void dispose() {
    _description.dispose();
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  String? _coordinate(String? text, double max) {
    final value = double.tryParse(text ?? '');
    return value == null || !value.isFinite || value.abs() > max
        ? context.bi('أدخل إحداثيات صحيحة', 'Enter a valid coordinate')
        : null;
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final category = _category;
    final description = _description.text.trim();
    final latitude = double.parse(_latitude.text);
    final longitude = double.parse(_longitude.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    final client = http.Client();
    try {
      if (!localSubmissionEnabled ||
          Firebase.app().options.projectId != 'demo-rasd') {
        throw StateError('Local preview only.');
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Sign in as a demo citizen.');
      final token = await user.getIdToken();
      if (!mounted) return;
      if (token == null || FirebaseAuth.instance.currentUser?.uid != user.uid) {
        throw StateError('Session changed. Sign in again.');
      }
      final reportId = await LocalReportSubmissionService(client).submit(
        token: token,
        category: category,
        description: description,
        latitude: latitude,
        longitude: longitude,
        image: _image,
      );
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return;
      }
      context.go('/reports/$reportId');
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is StateError
              ? error.message.toString()
              : context.bi(
                  'تعذر الإرسال. تحقق من الاتصال بالخادم وحدّث البلاغات قبل إعادة المحاولة.',
                  'Unable to submit. Check the backend and refresh Reports before retrying.',
                ),
        );
      }
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            context.bi(
              'بلاغ جديد — معاينة محلية',
              'New report — local preview',
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(
                      context.bi(
                        'لاختبار التكامل فقط. صورة تجريبية وإحداثيات مدخلة يدوياً، دون تحديد موقع مباشر أو توقع ذكاء اصطناعي.',
                        'Integration test only. Synthetic image and manually entered GPS; no live location or AI prediction.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Image.memory(_image, height: 120, fit: BoxFit.contain),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _category,
                      decoration: InputDecoration(
                        labelText: context.bi('التصنيف', 'Category'),
                      ),
                      items: [
                        for (final key in ReportCategories.current)
                          DropdownMenuItem(
                            value: key,
                            child: Text(context.categoryLabel(key)),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() => _category = value!),
                    ),
                    TextFormField(
                      controller: _description,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: context.bi('الوصف', 'Description'),
                      ),
                      maxLength: 2000,
                      maxLines: 3,
                    ),
                    TextFormField(
                      controller: _latitude,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: context.bi('خط العرض', 'Latitude'),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      validator: (v) => _coordinate(v, 90),
                    ),
                    TextFormField(
                      controller: _longitude,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: context.bi('خط الطول', 'Longitude'),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      validator: (v) => _coordinate(v, 180),
                    ),
                    const SizedBox(height: 12),
                    if (_error != null)
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(
                        _busy
                            ? context.bi('جاري الإرسال…', 'Submitting…')
                            : context.bi('إرسال البلاغ', 'Submit report'),
                      ),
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
