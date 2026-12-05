import 'package:completebyte_pos_mobile/features/pos/presentation/product_image_lightbox.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('corrected: multi-photo lightbox can move between views', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                key: const Key('open_gallery'),
                onPressed: () => showProductImageLightbox(
                  context,
                  imageUrls: const [
                    'https://example.com/a.jpg',
                    'https://example.com/b.jpg',
                  ],
                  title: 'Cooker',
                  subtitle: 'CK-1',
                ),
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_gallery')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('product_image_lightbox_counter')), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.textContaining('2 views'), findsOneWidget);

    await tester.tap(find.byKey(const Key('product_image_lightbox_next')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('product_image_lightbox_prev')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('product_image_lightbox_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('product_image_lightbox_counter')), findsNothing);
  });

  testWidgets('security: empty urls do not open a dialog', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => showProductImageLightbox(
                  context,
                  imageUrls: const [],
                  imageUrl: '',
                  title: 'Empty',
                ),
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('product_image_lightbox_close')), findsNothing);
  });
}
