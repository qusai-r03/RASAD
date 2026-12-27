import '../../../core/l10n/ui_language.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class CorrectionEvidencePanel extends StatelessWidget {
  final ImageProvider<Object>? image;

  final ValueListenable<bool>? imageAccess;

  const CorrectionEvidencePanel({super.key, this.image, this.imageAccess});

  Widget _loading(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),

          const SizedBox(height: 12),

          Text(context.bi('جاري تحميل الصورة...', 'Loading image...')),
        ],
      ),
    );
  }

  Widget _error(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.broken_image_outlined,
              size: 44,
              color: Colors.grey,
            ),

            const SizedBox(height: 12),

            Text(
              context.bi(
                'تعذر تحميل الصورة المرفقة.',
                'Unable to load the attached image.',
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _accessExpired(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          key: const Key('correction_evidence_access_expired'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 44, color: Colors.grey),

            const SizedBox(height: 12),

            Text(
              context.bi(
                'انتهت صلاحية عرض الصورة. أغلق العرض وأعد تحميلها.',
                'Image access has expired. Close the viewer and reload the image.',
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _guarded(Widget Function() builder) {
    final access = imageAccess;

    if (access == null) {
      return builder();
    }

    return ValueListenableBuilder<bool>(
      valueListenable: access,
      builder: (context, allowed, child) {
        if (!allowed) {
          return _accessExpired(context);
        }

        return builder();
      },
    );
  }

  Widget _buildImage({
    required BuildContext context,
    required ImageProvider<Object> provider,
    required BoxFit fit,
  }) {
    return Image(
      image: provider,
      fit: fit,
      width: double.infinity,
      semanticLabel: context.bi(
        'الصورة التوضيحية لطلب التصحيح',
        'Correction request evidence image',
      ),

      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) {
          return child;
        }

        return _loading(context);
      },

      errorBuilder: (context, error, stackTrace) {
        return _error(context);
      },
    );
  }

  void _openFullImage(BuildContext context, ImageProvider<Object> provider) {
    if (imageAccess?.value == false) {
      return;
    }

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: Directionality.of(context),

          child: Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(
                title: Text(context.bi('الصورة التوضيحية', 'Supporting image')),

                leading: IconButton(
                  tooltip: context.bi('إغلاق', 'Close'),

                  icon: const Icon(Icons.close),

                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                  },
                ),
              ),

              body: SafeArea(
                child: _guarded(
                  () => Column(
                    children: [
                      Expanded(
                        child: InteractiveViewer(
                          minScale: 1,
                          maxScale: 5,

                          child: Center(
                            child: _buildImage(
                              context: context,
                              provider: provider,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),

                      Padding(
                        padding: const EdgeInsets.all(16),

                        child: Text(
                          context.bi(
                            'يمكنك تكبير الصورة وتحريكها',
                            'You can zoom and pan the image',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = image;
    final theme = Theme.of(context);

    return Directionality(
      textDirection: Directionality.of(context),

      child: Card(
        margin: const EdgeInsets.only(bottom: 16),

        child: Padding(
          padding: const EdgeInsets.all(16),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [
              Text(
                context.bi(
                  'الصورة التوضيحية المرفقة',
                  'Attached evidence image',
                ),

                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const Divider(),

              const SizedBox(height: 8),

              if (provider == null)
                Container(
                  key: const Key('correction_evidence_empty'),

                  padding: const EdgeInsets.all(20),

                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,

                    borderRadius: BorderRadius.circular(12),
                  ),

                  child: Column(
                    children: [
                      const Icon(
                        Icons.image_not_supported_outlined,
                        size: 40,
                        color: Colors.grey,
                      ),

                      const SizedBox(height: 12),

                      Text(
                        context.bi(
                          'لا توجد صورة مرفقة بهذا الطلب.',
                          'No image is attached to this request.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              else
                _guarded(
                  () => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,

                    children: [
                      SizedBox(
                        height: 240,

                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),

                          child: _buildImage(
                            context: context,
                            provider: provider,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      OutlinedButton.icon(
                        key: const Key('correction_evidence_expand'),

                        onPressed: () {
                          _openFullImage(context, provider);
                        },

                        icon: const Icon(Icons.zoom_in),

                        label: Text(
                          context.bi(
                            'عرض الصورة بالحجم الكامل',
                            'View full-size image',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
