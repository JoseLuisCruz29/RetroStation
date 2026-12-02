import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Rect, Size, Offset;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/database.dart';
import '../storage/storage_providers.dart';

/// Consolas de dos pantallas (DS y 3DS): dónde está cada pantalla dentro de
/// la imagen que entrega el núcleo. Los núcleos siempre dibujan la superior
/// encima de la táctil (sin hueco); la app las recorta y las coloca según la
/// disposición elegida.
class DualScreenSpec {
  const DualScreenSpec({
    required this.topSource,
    required this.bottomSource,
    required this.topAspect,
    required this.bottomAspect,
  });

  /// Zona de cada pantalla en la imagen del núcleo, en fracciones (0..1).
  final Rect topSource;
  final Rect bottomSource;

  /// Proporción ancho/alto de cada pantalla.
  final double topAspect;
  final double bottomAspect;

  static DualScreenSpec? forConsole(String consoleId) => switch (consoleId) {
        // DeSmuME y melonDS: 256×384, dos pantallas de 256×192.
        'nds' => const DualScreenSpec(
            topSource: Rect.fromLTRB(0, 0, 1, 0.5),
            bottomSource: Rect.fromLTRB(0, 0.5, 1, 1),
            topAspect: 4 / 3,
            bottomAspect: 4 / 3,
          ),
        // Azahar (disposición "default"): 400×480; superior de 400×240 y
        // táctil de 320×240 centrada debajo (de x = 40 a x = 360).
        '3ds' => const DualScreenSpec(
            topSource: Rect.fromLTRB(0, 0, 1, 0.5),
            bottomSource: Rect.fromLTRB(0.1, 0.5, 0.9, 1),
            topAspect: 5 / 3,
            bottomAspect: 4 / 3,
          ),
        _ => null,
      };
}

/// Disposiciones de las pantallas. Las tres últimas las diseña el usuario.
enum ScreenPreset {
  stacked('Predeterminada', 'Superior arriba y táctil abajo'),
  stackedSwapped('Invertida', 'Táctil arriba y superior abajo'),
  sideBySide('Lado a lado', 'Superior a la izquierda, táctil a la derecha'),
  sideBySideSwapped('Lado a lado invertida', 'Táctil a la izquierda, superior a la derecha'),
  bigTop('Superior grande', 'La superior grande y la táctil pequeña al lado'),
  bigBottom('Táctil grande', 'La táctil grande y la superior pequeña al lado'),
  topOnly('Solo superior', 'La táctil no se ve'),
  bottomOnly('Solo táctil', 'La superior no se ve'),
  custom1('Personalizada 1', 'Colócalas como quieras'),
  custom2('Personalizada 2', 'Colócalas como quieras'),
  custom3('Personalizada 3', 'Colócalas como quieras');

  const ScreenPreset(this.label, this.description);
  final String label;
  final String description;

  bool get isCustom => customSlot != null;

  /// 1, 2 o 3 en las personalizadas.
  int? get customSlot => switch (this) {
        custom1 => 1,
        custom2 => 2,
        custom3 => 3,
        _ => null,
      };

  static ScreenPreset forSlot(int slot) => [custom1, custom2, custom3][slot - 1];
}

/// Disposición personalizada: cada pantalla en fracciones (0..1) de la zona
/// de juego. null = la pantalla está oculta.
class CustomScreens {
  const CustomScreens({this.top, this.bottom});

  final Rect? top;
  final Rect? bottom;

  static List<double>? _r(Rect? r) => r == null ? null : [r.left, r.top, r.width, r.height];

  static Rect? _rect(Object? v) {
    if (v is! List || v.length != 4) return null;
    final n = [for (final x in v) (x as num).toDouble()];
    return Rect.fromLTWH(n[0], n[1], n[2], n[3]);
  }

  String encode() => jsonEncode({'top': _r(top), 'bottom': _r(bottom)});

  static CustomScreens? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final c = CustomScreens(top: _rect(m['top']), bottom: _rect(m['bottom']));
      return c.top == null && c.bottom == null ? null : c;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}

/// Resultado: tamaño total (dp) y posición de cada pantalla dentro de él.
class ScreenRects {
  const ScreenRects(this.size, this.top, this.bottom);

  final Size size;
  final Rect? top;
  final Rect? bottom;
}

abstract final class ScreenArranger {
  /// Tamaño de la táctil/superior pequeña frente a la grande.
  static const _smallRatio = 0.5;

  /// Coloca las pantallas en [area]. Las fijas ocupan solo lo que necesitan
  /// (así en vertical los controles ganan sitio); las personalizadas, toda
  /// la zona.
  static ScreenRects arrange(DualScreenSpec spec, ScreenPreset preset, Size area, {CustomScreens? custom}) {
    if (area.width <= 0 || area.height <= 0) return ScreenRects(Size.zero, null, null);
    final tA = spec.topAspect, bA = spec.bottomAspect;
    switch (preset) {
      case ScreenPreset.stacked:
        return _stack(area, tA, bA, swapped: false);
      case ScreenPreset.stackedSwapped:
        return _stack(area, tA, bA, swapped: true);
      case ScreenPreset.sideBySide:
        return _side(area, tA, bA, swapped: false);
      case ScreenPreset.sideBySideSwapped:
        return _side(area, tA, bA, swapped: true);
      case ScreenPreset.bigTop:
        return _big(area, tA, bA, bigIsTop: true);
      case ScreenPreset.bigBottom:
        return _big(area, tA, bA, bigIsTop: false);
      case ScreenPreset.topOnly:
        final r = _fit(Offset.zero & area, tA);
        return ScreenRects(r.size, Offset.zero & r.size, null);
      case ScreenPreset.bottomOnly:
        final r = _fit(Offset.zero & area, bA);
        return ScreenRects(r.size, null, Offset.zero & r.size);
      case ScreenPreset.custom1 || ScreenPreset.custom2 || ScreenPreset.custom3:
        final c = custom ?? defaultCustom(spec, area);
        Rect? place(Rect? n, double aspect) => n == null
            ? null
            : _fit(Rect.fromLTWH(n.left * area.width, n.top * area.height, n.width * area.width,
                n.height * area.height), aspect);
        return ScreenRects(area, place(c.top, tA), place(c.bottom, bA));
    }
  }

  /// Punto de partida de una personalizada nueva: la predeterminada.
  static CustomScreens defaultCustom(DualScreenSpec spec, Size area) {
    final s = _stack(area, spec.topAspect, spec.bottomAspect, swapped: false);
    final dx = (area.width - s.size.width) / 2, dy = (area.height - s.size.height) / 2;
    Rect norm(Rect r) => Rect.fromLTWH(
        (r.left + dx) / area.width, (r.top + dy) / area.height, r.width / area.width, r.height / area.height);
    return CustomScreens(top: norm(s.top!), bottom: norm(s.bottom!));
  }

  /// Mayor rectángulo de proporción [aspect] centrado dentro de [box].
  static Rect _fit(Rect box, double aspect) {
    var w = box.width, h = w / aspect;
    if (h > box.height) {
      h = box.height;
      w = h * aspect;
    }
    return Rect.fromLTWH(box.left + (box.width - w) / 2, box.top + (box.height - h) / 2, w, h);
  }

  // Una encima de otra, las dos a la misma altura (como la consola real).
  static ScreenRects _stack(Size area, double tA, double bA, {required bool swapped}) {
    final a1 = swapped ? bA : tA, a2 = swapped ? tA : bA;
    final maxA = math.max(a1, a2);
    final h = math.min(area.width / maxA, area.height / 2);
    final size = Size(maxA * h, 2 * h);
    final first = Rect.fromLTWH((size.width - a1 * h) / 2, 0, a1 * h, h);
    final second = Rect.fromLTWH((size.width - a2 * h) / 2, h, a2 * h, h);
    return swapped ? ScreenRects(size, second, first) : ScreenRects(size, first, second);
  }

  static ScreenRects _side(Size area, double tA, double bA, {required bool swapped}) {
    final a1 = swapped ? bA : tA, a2 = swapped ? tA : bA;
    final h = math.min(area.width / (a1 + a2), area.height);
    final size = Size((a1 + a2) * h, h);
    final first = Rect.fromLTWH(0, 0, a1 * h, h);
    final second = Rect.fromLTWH(a1 * h, 0, a2 * h, h);
    return swapped ? ScreenRects(size, second, first) : ScreenRects(size, first, second);
  }

  /// Una grande y otra a la mitad de tamaño: al lado (abajo a la derecha) o
  /// debajo, lo que deje más grande la pantalla principal.
  static ScreenRects _big(Size area, double tA, double bA, {required bool bigIsTop}) {
    final aL = bigIsTop ? tA : bA, aS = bigIsTop ? bA : tA;
    const r = _smallRatio;
    final hSide = math.min(area.width / (aL + aS * r), area.height);
    final hBelow = math.min(area.width / math.max(aL, aS * r), area.height / (1 + r));
    final Size size;
    final Rect large, small;
    if (hSide >= hBelow) {
      final h = hSide;
      size = Size((aL + aS * r) * h, h);
      large = Rect.fromLTWH(0, 0, aL * h, h);
      small = Rect.fromLTWH(aL * h, h - r * h, aS * r * h, r * h);
    } else {
      final h = hBelow;
      size = Size(math.max(aL, aS * r) * h, (1 + r) * h);
      large = Rect.fromLTWH((size.width - aL * h) / 2, 0, aL * h, h);
      small = Rect.fromLTWH((size.width - aS * r * h) / 2, h, aS * r * h, r * h);
    }
    return bigIsTop ? ScreenRects(size, large, small) : ScreenRects(size, small, large);
  }

  /// Zona de juego para las pantallas, igual que la calcula el reproductor:
  /// en vertical el 58 % del alto (debajo van los controles); en horizontal
  /// el 60 % central (los controles van a los lados), o toda la pantalla si
  /// la disposición es personalizada.
  static Size playArea(Size body, {required bool landscape, required bool custom, required bool desktop}) {
    const bar = 48.0;
    if (desktop) return Size(body.width, math.max(0, body.height - bar - 28));
    if (!landscape) return Size(body.width, body.height * 0.58);
    return Size(custom ? body.width : body.width * 0.6, math.max(0, body.height - bar));
  }
}

/// Elección del usuario en una consola: disposición por orientación y sus
/// tres personalizadas (también por orientación).
class ScreenLayoutPrefs {
  const ScreenLayoutPrefs(this._values);

  static const empty = ScreenLayoutPrefs({});

  final Map<String, String> _values;

  static String _o(bool landscape) => landscape ? 'landscape' : 'portrait';

  ScreenPreset preset({required bool landscape}) =>
      ScreenPreset.values.where((p) => p.name == _values[_o(landscape)]).firstOrNull ?? ScreenPreset.stacked;

  CustomScreens? custom(int slot, {required bool landscape}) =>
      CustomScreens.decode(_values['${_o(landscape)}.custom$slot']);
}

/// Se guarda como `screens.<consola>.<orientación>[.customN]`.
class ScreenLayoutRepository {
  ScreenLayoutRepository(this._db);

  final AppDatabase _db;

  static String _prefix(String consoleId) => 'screens.$consoleId.';

  Stream<ScreenLayoutPrefs> watch(String consoleId) {
    final prefix = _prefix(consoleId);
    return (_db.select(_db.settingEntries)..where((s) => s.key.like('$prefix%'))).watch().map((rows) =>
        ScreenLayoutPrefs({for (final r in rows) r.key.substring(prefix.length): r.value}));
  }

  Future<void> _set(String key, String? value) async {
    if (value == null) {
      await (_db.delete(_db.settingEntries)..where((s) => s.key.equals(key))).go();
    } else {
      await _db
          .into(_db.settingEntries)
          .insertOnConflictUpdate(SettingEntriesCompanion.insert(key: key, value: value));
    }
  }

  Future<void> setPreset(String consoleId, {required bool landscape, required ScreenPreset preset}) =>
      _set('${_prefix(consoleId)}${ScreenLayoutPrefs._o(landscape)}',
          preset == ScreenPreset.stacked ? null : preset.name);

  Future<void> setCustom(String consoleId, int slot, {required bool landscape, CustomScreens? screens}) =>
      _set('${_prefix(consoleId)}${ScreenLayoutPrefs._o(landscape)}.custom$slot', screens?.encode());
}

final screenLayoutRepositoryProvider =
    Provider<ScreenLayoutRepository>((ref) => ScreenLayoutRepository(ref.watch(databaseProvider)));

final screenLayoutProvider = StreamProvider.family<ScreenLayoutPrefs, String>(
  (ref, consoleId) => ref.watch(screenLayoutRepositoryProvider).watch(consoleId),
);
