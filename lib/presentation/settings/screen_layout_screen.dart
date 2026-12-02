import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engines/console.dart';
import '../../engines/console_registry.dart';
import '../../settings/dual_screen.dart';
import '../player/dual_screen_view.dart';

/// Zona de juego de referencia para los dibujos y el editor: la del
/// reproductor en esta pantalla, en la orientación indicada.
Size _referenceArea(BuildContext context, {required bool landscape, required bool custom}) {
  final mq = MediaQuery.of(context);
  final desktop = isWindowsDesktop();
  final s = mq.size;
  final long = math.max(s.width, s.height), short = math.min(s.width, s.height);
  final body = desktop ? s : (landscape ? Size(long, short) : Size(short, long - 48));
  return ScreenArranger.playArea(body, landscape: landscape, custom: custom, desktop: desktop);
}

/// Disposición de las pantallas de DS/3DS: fijas y tres personalizadas, por
/// orientación. Se aplica al momento (también con el juego abierto).
class ScreenLayoutScreen extends ConsumerStatefulWidget {
  const ScreenLayoutScreen({super.key, required this.consoleId, this.initialLandscape = false});

  final String consoleId;
  final bool initialLandscape;

  @override
  ConsumerState<ScreenLayoutScreen> createState() => _ScreenLayoutScreenState();
}

class _ScreenLayoutScreenState extends ConsumerState<ScreenLayoutScreen> {
  // En el PC solo hay una disposición (la "horizontal").
  late bool _landscape = isWindowsDesktop() || widget.initialLandscape;

  @override
  Widget build(BuildContext context) {
    final spec = DualScreenSpec.forConsole(widget.consoleId)!;
    final prefs = ref.watch(screenLayoutProvider(widget.consoleId)).value ?? ScreenLayoutPrefs.empty;
    final repo = ref.read(screenLayoutRepositoryProvider);
    final selected = prefs.preset(landscape: _landscape);
    final theme = Theme.of(context);
    final name = ConsoleRegistry.byId(widget.consoleId)?.shortName ?? widget.consoleId;
    final desktop = isWindowsDesktop();

    Widget card(ScreenPreset p) {
      final area = _referenceArea(context, landscape: _landscape, custom: p.isCustom);
      final custom = p.customSlot == null ? null : prefs.custom(p.customSlot!, landscape: _landscape);
      final rects = ScreenArranger.arrange(spec, p, area, custom: custom);
      final isSel = p == selected;
      return Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: isSel ? theme.colorScheme.primary : Colors.transparent, width: 2),
        ),
        child: InkWell(
          onTap: () => repo.setPreset(widget.consoleId, landscape: _landscape, preset: p),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Center(child: ScreenLayoutPreview(rects: rects, area: area, selected: isSel)),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  if (isSel) Icon(Icons.check_circle_rounded, size: 16, color: theme.colorScheme.primary),
                  if (isSel) const SizedBox(width: 4),
                  Expanded(
                    child: Text(p.label,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
                  ),
                  if (p.isCustom)
                    IconButton(
                      tooltip: 'Editar',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ScreenLayoutEditorScreen(
                          consoleId: widget.consoleId,
                          slot: p.customSlot!,
                          landscape: _landscape,
                        ),
                      )),
                    ),
                ]),
                Text(p.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text('Pantallas de $name')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (!desktop)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Vertical'), icon: Icon(Icons.stay_current_portrait)),
                ButtonSegment(value: true, label: Text('Horizontal'), icon: Icon(Icons.stay_current_landscape)),
              ],
              selected: {_landscape},
              onSelectionChanged: (s) => setState(() => _landscape = s.first),
            ),
          const SizedBox(height: 8),
          Text(
            'Toca una disposición para usarla; se aplica al momento. 1 = pantalla superior, '
            '2 = pantalla táctil. En las personalizadas pulsa el lápiz para colocar cada pantalla '
            'donde quieras.${desktop ? '' : ' Vertical y horizontal se guardan por separado.'}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: _landscape ? 2 : 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: _landscape ? 1.1 : 0.62,
            children: [for (final p in ScreenPreset.values) card(p)],
          ),
        ],
      ),
    );
  }
}

/// Editor de una disposición personalizada: arrastra cada pantalla para
/// moverla y la esquina para cambiar su tamaño.
class ScreenLayoutEditorScreen extends ConsumerStatefulWidget {
  const ScreenLayoutEditorScreen({
    super.key,
    required this.consoleId,
    required this.slot,
    required this.landscape,
  });

  final String consoleId;
  final int slot;
  final bool landscape;

  @override
  ConsumerState<ScreenLayoutEditorScreen> createState() => _ScreenLayoutEditorScreenState();
}

enum _Which { top, bottom }

class _ScreenLayoutEditorScreenState extends ConsumerState<ScreenLayoutEditorScreen> {
  late final DualScreenSpec _spec = DualScreenSpec.forConsole(widget.consoleId)!;

  /// Pantallas en fracciones de la zona (null = oculta).
  Rect? _top;
  Rect? _bottom;
  bool _loaded = false;
  bool _dirty = false;
  _Which _selected = _Which.bottom;

  Size _area(BuildContext context) => _referenceArea(context, landscape: widget.landscape, custom: true);

  void _load(BuildContext context) {
    if (_loaded) return;
    _loaded = true;
    final prefs = ref.read(screenLayoutProvider(widget.consoleId)).value ?? ScreenLayoutPrefs.empty;
    final c = prefs.custom(widget.slot, landscape: widget.landscape) ??
        ScreenArranger.defaultCustom(_spec, _area(context));
    _top = c.top;
    _bottom = c.bottom;
  }

  double _aspect(_Which w) => w == _Which.top ? _spec.topAspect : _spec.bottomAspect;
  Rect? _get(_Which w) => w == _Which.top ? _top : _bottom;

  void _put(_Which w, Rect? r) => setState(() {
        if (w == _Which.top) {
          _top = r;
        } else {
          _bottom = r;
        }
        _dirty = true;
      });

  /// Mantiene la pantalla dentro de la zona.
  Rect _clampRect(Rect r) {
    final w = r.width.clamp(0.05, 1.0), h = r.height.clamp(0.05, 1.0);
    return Rect.fromLTWH(r.left.clamp(0.0, 1 - w), r.top.clamp(0.0, 1 - h), w, h);
  }

  /// Ancho en fracciones -> rectángulo con la proporción de la pantalla.
  Rect _withWidth(_Which which, Rect r, double width, Size area) {
    final aspect = _aspect(which);
    var w = width;
    var h = (w * area.width / aspect) / area.height;
    // Que quepa entera: si es demasiado alta, manda el alto.
    if (h > 1) {
      h = 1;
      w = (h * area.height * aspect) / area.width;
    }
    if (w > 1) {
      w = 1;
      h = (w * area.width / aspect) / area.height;
    }
    return _clampRect(Rect.fromLTWH(r.left, r.top, w, h));
  }

  Future<void> _save() async {
    await ref.read(screenLayoutRepositoryProvider).setCustom(widget.consoleId, widget.slot,
        landscape: widget.landscape, screens: CustomScreens(top: _top, bottom: _bottom));
    // Guardar una personalizada la deja elegida.
    await ref
        .read(screenLayoutRepositoryProvider)
        .setPreset(widget.consoleId, landscape: widget.landscape, preset: ScreenPreset.forSlot(widget.slot));
    if (!mounted) return;
    setState(() => _dirty = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Personalizada ${widget.slot} guardada y en uso')));
  }

  @override
  Widget build(BuildContext context) {
    _load(context);
    final theme = Theme.of(context);
    final area = _area(context);
    final sel = _get(_selected);

    return Scaffold(
      appBar: AppBar(
        title: Text('Personalizada ${widget.slot} · ${widget.landscape ? 'Horizontal' : 'Vertical'}'),
        actions: [TextButton(onPressed: _dirty ? _save : null, child: const Text('Guardar'))],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Arrastra una pantalla para moverla y su esquina para cambiar el tamaño. '
              '${widget.landscape ? 'Las franjas grises son donde van los controles.' : 'Los controles van debajo de esta zona.'}',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: FittedBox(
                  child: SizedBox.fromSize(
                    size: area,
                    child: _Canvas(
                      area: area,
                      landscape: widget.landscape && !isWindowsDesktop(),
                      top: _top,
                      bottom: _bottom,
                      topAspect: _spec.topAspect,
                      bottomAspect: _spec.bottomAspect,
                      selected: _selected,
                      onSelect: (w) => setState(() => _selected = w),
                      onMove: (w, d) {
                        final r = _get(w);
                        if (r == null) return;
                        _put(w, _clampRect(r.shift(Offset(d.dx / area.width, d.dy / area.height))));
                      },
                      onResize: (w, d) {
                        final r = _get(w);
                        if (r == null) return;
                        _put(w, _withWidth(w, r, r.width + d.dx / area.width, area));
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SegmentedButton<_Which>(
              segments: const [
                ButtonSegment(value: _Which.top, label: Text('1 · Superior')),
                ButtonSegment(value: _Which.bottom, label: Text('2 · Táctil')),
              ],
              selected: {_selected},
              onSelectionChanged: (s) => setState(() => _selected = s.first),
            ),
          ),
          SwitchListTile(
            title: Text(_selected == _Which.top ? 'Mostrar la pantalla superior' : 'Mostrar la pantalla táctil'),
            value: sel != null,
            onChanged: (on) {
              final other = _get(_selected == _Which.top ? _Which.bottom : _Which.top);
              if (!on && other == null) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('Al menos una pantalla tiene que verse')));
                return;
              }
              _put(
                _selected,
                on ? _withWidth(_selected, const Rect.fromLTWH(0.25, 0.25, 0.5, 0.5), 0.5, area) : null,
              );
            },
          ),
          if (sel != null)
            ListTile(
              title: const Text('Tamaño'),
              subtitle: Slider(
                value: sel.width.clamp(0.1, 1.0),
                min: 0.1,
                max: 1,
                label: '${(sel.width * 100).round()} %',
                onChanged: (v) => _put(_selected, _withWidth(_selected, sel, v, area)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.swap_vert_rounded),
                  label: const Text('Intercambiar'),
                  onPressed: _top == null || _bottom == null
                      ? null
                      : () {
                          final t = _top!, b = _bottom!;
                          // Cada una toma el sitio de la otra con el mismo alto.
                          _put(_Which.top, _withWidth(_Which.top, b, b.width, area));
                          _put(_Which.bottom, _withWidth(_Which.bottom, t, t.width, area));
                        },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Restablecer'),
                  onPressed: () {
                    final d = ScreenArranger.defaultCustom(_spec, area);
                    _put(_Which.top, d.top);
                    _put(_Which.bottom, d.bottom);
                  },
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _Canvas extends StatefulWidget {
  const _Canvas({
    required this.area,
    required this.landscape,
    required this.top,
    required this.bottom,
    required this.topAspect,
    required this.bottomAspect,
    required this.selected,
    required this.onSelect,
    required this.onMove,
    required this.onResize,
  });

  final Size area;
  final bool landscape;
  final Rect? top;
  final Rect? bottom;
  final double topAspect;
  final double bottomAspect;
  final _Which selected;
  final ValueChanged<_Which> onSelect;
  final void Function(_Which which, Offset delta) onMove;
  final void Function(_Which which, Offset delta) onResize;

  @override
  State<_Canvas> createState() => _CanvasState();
}

class _CanvasState extends State<_Canvas> {
  _Which? _dragging;
  bool _resizing = false;

  static const _handle = 28.0;

  Rect? _px(Rect? n, double aspect) {
    if (n == null) return null;
    final a = widget.area;
    final box = Rect.fromLTWH(n.left * a.width, n.top * a.height, n.width * a.width, n.height * a.height);
    // Igual que al jugar: la pantalla conserva su proporción dentro del hueco.
    var w = box.width, h = w / aspect;
    if (h > box.height) {
      h = box.height;
      w = h * aspect;
    }
    return Rect.fromLTWH(box.left + (box.width - w) / 2, box.top + (box.height - h) / 2, w, h);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final top = _px(widget.top, widget.topAspect);
    final bottom = _px(widget.bottom, widget.bottomAspect);
    // La seleccionada se dibuja encima y recibe el toque primero.
    final order = widget.selected == _Which.top ? [_Which.bottom, _Which.top] : [_Which.top, _Which.bottom];
    Rect? rectOf(_Which w) => w == _Which.top ? top : bottom;

    return GestureDetector(
      onPanDown: (d) {
        _dragging = null;
        _resizing = false;
        for (final w in order.reversed) {
          final r = rectOf(w);
          if (r == null) continue;
          final corner = Rect.fromCenter(center: r.bottomRight, width: _handle * 1.6, height: _handle * 1.6);
          if (corner.contains(d.localPosition)) {
            _dragging = w;
            _resizing = true;
            break;
          }
          if (r.contains(d.localPosition)) {
            _dragging = w;
            break;
          }
        }
        if (_dragging != null) widget.onSelect(_dragging!);
      },
      onPanUpdate: (d) {
        final w = _dragging;
        if (w == null) return;
        _resizing ? widget.onResize(w, d.delta) : widget.onMove(w, d.delta);
      },
      onPanEnd: (_) => _dragging = null,
      child: DecoratedBox(
        decoration: BoxDecoration(color: Colors.black, border: Border.all(color: Colors.white24)),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (widget.landscape) ...[
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: widget.area.width * 0.2,
                child: const ColoredBox(color: Colors.white10),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: widget.area.width * 0.2,
                child: const ColoredBox(color: Colors.white10),
              ),
            ],
            for (final w in order)
              if (rectOf(w) case final r?)
                Positioned.fromRect(
                  rect: r,
                  child: _ScreenBox(
                    label: w == _Which.top ? '1 · Superior' : '2 · Táctil',
                    color: w == _Which.top ? scheme.primary : scheme.tertiary,
                    selected: widget.selected == w,
                    handle: _handle,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _ScreenBox extends StatelessWidget {
  const _ScreenBox({required this.label, required this.color, required this.selected, required this.handle});

  final String label;
  final Color color;
  final bool selected;
  final double handle;

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: color.withValues(alpha: selected ? 0.4 : 0.25),
              border: Border.all(color: color, width: selected ? 3 : 1.5),
            ),
            child: Center(
              child: FittedBox(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 18)),
                ),
              ),
            ),
          ),
          if (selected)
            Positioned(
              right: -handle / 2,
              bottom: -handle / 2,
              width: handle,
              height: handle,
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: const Icon(Icons.open_in_full_rounded, size: 16, color: Colors.black),
              ),
            ),
        ],
      );
}
