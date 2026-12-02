import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:retrostation/settings/dual_screen.dart';

void main() {
  final ds = DualScreenSpec.forConsole('nds')!;
  final n3ds = DualScreenSpec.forConsole('3ds')!;
  const portrait = Size(360, 450);
  const landscape = Size(480, 340);

  bool inside(Size area, Rect? r) =>
      r == null || (r.left >= -0.01 && r.top >= -0.01 && r.right <= area.width + 0.01 && r.bottom <= area.height + 0.01);

  test('todas las disposiciones caben y conservan la proporción', () {
    for (final spec in [ds, n3ds]) {
      for (final area in [portrait, landscape]) {
        for (final p in ScreenPreset.values) {
          final r = ScreenArranger.arrange(spec, p, area);
          expect(r.size.width, lessThanOrEqualTo(area.width + 0.01), reason: '$p');
          expect(r.size.height, lessThanOrEqualTo(area.height + 0.01), reason: '$p');
          expect(inside(r.size, r.top), isTrue, reason: '$p top');
          expect(inside(r.size, r.bottom), isTrue, reason: '$p bottom');
          if (r.top != null) expect(r.top!.width / r.top!.height, closeTo(spec.topAspect, 0.01));
          if (r.bottom != null) expect(r.bottom!.width / r.bottom!.height, closeTo(spec.bottomAspect, 0.01));
          expect(r.top != null || r.bottom != null, isTrue);
        }
      }
    }
  });

  test('predeterminada e invertida', () {
    final a = ScreenArranger.arrange(ds, ScreenPreset.stacked, portrait);
    expect(a.top!.top, lessThan(a.bottom!.top));
    final b = ScreenArranger.arrange(ds, ScreenPreset.stackedSwapped, portrait);
    expect(b.bottom!.top, lessThan(b.top!.top));
    final s = ScreenArranger.arrange(n3ds, ScreenPreset.sideBySide, landscape);
    expect(s.top!.left, lessThan(s.bottom!.left));
    expect(ScreenArranger.arrange(ds, ScreenPreset.topOnly, portrait).bottom, isNull);
    expect(ScreenArranger.arrange(ds, ScreenPreset.bottomOnly, portrait).top, isNull);
  });

  test('pantalla grande: la principal es mayor que la otra', () {
    final r = ScreenArranger.arrange(n3ds, ScreenPreset.bigBottom, landscape);
    expect(r.bottom!.height, greaterThan(r.top!.height));
  });

  test('personalizada: sin guardar parte de la predeterminada y se guarda/lee', () {
    final c = ScreenArranger.defaultCustom(ds, portrait);
    final r = ScreenArranger.arrange(ds, ScreenPreset.custom2, portrait);
    expect(r.size, portrait);
    expect(r.top!.top, lessThan(r.bottom!.top));
    final back = CustomScreens.decode(CustomScreens(top: c.top).encode())!;
    expect(back.bottom, isNull);
    expect(back.top!.left, closeTo(c.top!.left, 1e-9));
    expect(CustomScreens.decode('basura'), isNull);
    expect(CustomScreens.decode('{"top":null,"bottom":null}'), isNull);
  });

  test('preferencias: por defecto la predeterminada', () {
    expect(ScreenLayoutPrefs.empty.preset(landscape: true), ScreenPreset.stacked);
    expect(const ScreenLayoutPrefs({'landscape': 'sideBySide'}).preset(landscape: true), ScreenPreset.sideBySide);
    expect(const ScreenLayoutPrefs({'landscape': 'sideBySide'}).preset(landscape: false), ScreenPreset.stacked);
  });
}
