import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class CorrectionEvidencePanel extends StatelessWidget {
  final ImageProvider<Object>? image;

  final ValueListenable<bool>? imageAccess;

  const CorrectionEvidencePanel({super.key, this.image, this.imageAccess});

  Widget _loading() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),

          SizedBox(height: 12),

          Text('جاري تحميل الصورة...'),
        ],
      ),
    );
  }

  Widget _error() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, size: 44, color: Colors.grey),

            SizedBox(height: 12),

            Text('تعذر تحميل الصورة المرفقة.', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _accessExpired() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          key: Key('correction_evidence_access_expired'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 44, color: Colors.grey),

            SizedBox(height: 12),

            Text(
              'انتهت صلاحية عرض الصورة. أغلق العرض وأعد تحميلها.',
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
          return _accessExpired();
        }

        return builder();
      },
    );
  }

  Widget _buildImage({
    required ImageProvider<Object> provider,
    required BoxFit fit,
  }) {
    return Image(
      image: provider,
      fit: fit,
      width: double.infinity,
      semanticLabel: 'الصورة التوضيحية لطلب التصحيح',

      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) {
          return child;
        }

        return _loading();
      },

      errorBuilder: (context, error, stackTrace) {
        return _error();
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
          textDirection: TextDirection.rtl,

          child: Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(
                title: const Text('الصورة التوضيحية'),

                leading: IconButton(
                  tooltip: 'إغلاق',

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
                              provider: provider,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),

                      const Padding(
                        padding: EdgeInsets.all(16),

                        child: Text(
                          'يمكنك تكبير الصورة وتحريكها',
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
      textDirection: TextDirection.rtl,

      child: Card(
        margin: const EdgeInsets.only(bottom: 16),

        child: Padding(
          padding: const EdgeInsets.all(16),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [
              const Text(
                'الصورة التوضيحية المرفقة',

                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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

                  child: const Column(
                    children: [
                      Icon(
                        Icons.image_not_supported_outlined,
                        size: 40,
                        color: Colors.grey,
                      ),

                      SizedBox(height: 12),

                      Text(
                        'لا توجد صورة مرفقة بهذا الطلب.',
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

                        label: const Text('عرض الصورة بالحجم الكامل'),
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
