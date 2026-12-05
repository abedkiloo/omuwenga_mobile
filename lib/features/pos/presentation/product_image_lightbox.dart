import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';

/// Full-screen product image viewer with optional multi-photo navigation
/// (web ProductImageLightbox parity).
///
/// [imageUrls] holds 1–4 product views. When empty, [imageUrl] is used alone.
/// Swipe or use the arrows / thumb strip to change views. Pinch/tap to zoom.
Future<void> showProductImageLightbox(
  BuildContext context, {
  String? imageUrl,
  List<String>? imageUrls,
  required String title,
  String? subtitle,
  int initialIndex = 0,
}) {
  final urls = <String>[];
  final seen = <String>{};
  void add(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty || seen.contains(value)) return;
    seen.add(value);
    urls.add(value);
  }

  if (imageUrls != null) {
    for (final url in imageUrls.take(4)) {
      add(url);
    }
  }
  add(imageUrl);
  if (urls.isEmpty) return Future<void>.value();

  final start = initialIndex.clamp(0, urls.length - 1);
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.85),
    builder: (ctx) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: _ProductImageLightboxBody(
          imageUrls: urls,
          initialIndex: start,
          title: title,
          subtitle: subtitle,
        ),
      );
    },
  );
}

class _ProductImageLightboxBody extends StatefulWidget {
  const _ProductImageLightboxBody({
    required this.imageUrls,
    required this.initialIndex,
    required this.title,
    this.subtitle,
  });

  final List<String> imageUrls;
  final int initialIndex;
  final String title;
  final String? subtitle;

  @override
  State<_ProductImageLightboxBody> createState() =>
      _ProductImageLightboxBodyState();
}

class _ProductImageLightboxBodyState extends State<_ProductImageLightboxBody> {
  late final PageController _pages;
  late int _index;
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pages = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  bool get _multi => widget.imageUrls.length > 1;

  void _go(int delta) {
    if (!_multi) return;
    final next =
        (_index + delta + widget.imageUrls.length) % widget.imageUrls.length;
    _pages.animateToPage(
      next,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const Key('product_image_lightbox_close'),
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
            Flexible(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PageView.builder(
                    controller: _pages,
                    itemCount: widget.imageUrls.length,
                    onPageChanged: (i) => setState(() {
                      _index = i;
                      _scale = 1;
                    }),
                    itemBuilder: (context, i) {
                      final url = widget.imageUrls[i];
                      return GestureDetector(
                        onTap: () =>
                            setState(() => _scale = _scale > 1 ? 1 : 1.75),
                        child: InteractiveViewer(
                          minScale: 1,
                          maxScale: 4,
                          child: AnimatedScale(
                            scale: _scale,
                            duration: const Duration(milliseconds: 180),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                url,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Container(
                                  height: 220,
                                  color: AppColors.surface,
                                  alignment: Alignment.center,
                                  child: const Icon(
                                    Icons.broken_image_outlined,
                                    size: 48,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (_multi) ...[
                    Positioned(
                      left: 4,
                      child: _NavButton(
                        key: const Key('product_image_lightbox_prev'),
                        icon: Icons.chevron_left,
                        onPressed: () => _go(-1),
                      ),
                    ),
                    Positioned(
                      right: 4,
                      child: _NavButton(
                        key: const Key('product_image_lightbox_next'),
                        icon: Icons.chevron_right,
                        onPressed: () => _go(1),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${_index + 1} / ${widget.imageUrls.length}',
                          key: const Key('product_image_lightbox_counter'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_multi) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 56,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.imageUrls.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final selected = i == _index;
                    return GestureDetector(
                      onTap: () => _pages.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 56,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? Colors.white : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.network(
                            widget.imageUrls[i],
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: AppColors.surface,
                              child: const Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              decoration: BoxDecoration(
                color: const Color(0xFF18181B),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (widget.subtitle != null &&
                      widget.subtitle!.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      widget.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (_multi) '${widget.imageUrls.length} views · ',
                      if (_scale > 1) 'Tap image to zoom out' else 'Tap image to zoom',
                    ].join(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white54,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    super.key,
    required this.icon,
    required this.onPressed,
  });

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }
}
