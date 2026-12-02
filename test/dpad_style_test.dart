import 'package:flutter_test/flutter_test.dart';
import 'package:retrostation/settings/app_settings.dart';

void main() {
  test('la cruceta es en cruz por defecto', () {
    expect(const AppSettings().dpadStyle, DpadStyle.cruz);
    expect(AppSettings.fromMap(const {}).dpadStyle, DpadStyle.cruz);
  });

  test('el estilo de cruceta se guarda y se lee', () {
    final s = const AppSettings().copyWith(dpadStyle: DpadStyle.botones);
    expect(AppSettings.fromMap(s.toMap()).dpadStyle, DpadStyle.botones);
    expect(s.copyWith(volume: 0.5).dpadStyle, DpadStyle.botones);
  });

  test('un valor desconocido vuelve a la cruz', () {
    expect(AppSettings.fromMap(const {'controls.dpad': 'otra'}).dpadStyle, DpadStyle.cruz);
  });
}
