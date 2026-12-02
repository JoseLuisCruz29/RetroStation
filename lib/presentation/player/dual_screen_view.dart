import 'package:material_ui/material_ui.dart';

import '../../settings/dual_screen.dart';

/// Las dos pantallas de DS/3DS colocadas según [rects]. [frame] es la imagen
/// completa del núcleo (superior encima de táctil): cada pantalla muestra
/// solo su trozo. Los toques en la táctil se envían en coordenadas de la
/// imagen completa (0..1), que es lo que espera el núcleo.
class DualScreenView extends StatelessWidget {
  const DualScreenView({
    super.key,
    required this.spec,
    required this.rects,
    required this.frame,
    required this.onTouch,
  });

  final DualScreenSpec spec;
  final ScreenRects rects;
  final Widget frame;
  final void Function(double x, double y, bool down) onTouch;

  @override
  Widget build(BuildContext context) {
    final top = rects.top, bottom = rects.bottom;
    return Stack(
      children: [
        if (top != null)
          Positioned.fromRect(rect: top, child: CroppedFrame(source: spec.topSource, child: frame)),
        if (bottom != null)
          Positioned.fromRect(
            rect: bottom,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _send(e.localPosition, bottom.size, true),
              onPointerMove: (e) => _send(e.localPosition, bottom.size, true),
              onPointerUp: (e) => _send(e.localPosition, bottom.size, false),
              onPointerCancel: (e) => _send(e.localPosition, bottom.size, false),
              child: CroppedFrame(source: spec.bottomSource, child: frame),
            ),
          ),
      ],
    );
  }

  void _send(Offset p, Size size, bool down) {
    final s = spec.bottomSource;
    final u = (p.dx / size.width).clamp(0.0, 1.0);
    final v = (p.dy / size.height).clamp(0.0, 1.0);
    onTouch(s.left + u * s.width, s.top + v * s.height, down);
  }
}

/// Muestra solo la zona [source] (fracciones 0..1) de [child], estirada al
/// tamaño disponible.
class CroppedFrame extends StatelessWidget {
  const CroppedFrame({super.key, required this.source, required this.child});

  final Rect source;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / source.width;
        final h = c.maxHeight / source.height;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: w,
            maxWidth: w,
            minHeight: h,
            maxHeight: h,
            child: Transform.translate(
              offset: Offset(-source.left * w, -source.top * h),
              child: child,
            ),
          ),
        );
      });
}

/// Dibujo pequeño de una disposición (para elegirla en Ajustes).
class ScreenLayoutPreview extends StatelessWidget {
  const ScreenLayoutPreview({super.key, required this.rects, required this.area, this.selected = false});

  final ScreenRects rects;

  /// Zona completa de juego (las fijas se centran dentro, como al jugar).
  final Size area;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AspectRatio(
      aspectRatio: area.width / area.height,
      child: CustomPaint(
        painter: _PreviewPainter(
          rects: rects,
          area: area,
          top: scheme.primary,
          bottom: scheme.tertiary,
          frame: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter({
    required this.rects,
    required this.area,
    required this.top,
    required this.bottom,
    required this.frame,
  });

  final ScreenRects rects;
  final Size area;
  final Color top;
  final Color bottom;
  final Color frame;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / area.width;
    final origin = Offset((area.width - rects.size.width) / 2, (area.height - rects.size.height) / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
      Paint()..color = Colors.black,
    );
    void screen(Rect? r, Color c, String label) {
      if (r == null) return;
      final rr = Rect.fromLTWH((r.left + origin.dx) * k, (r.top + origin.dy) * k, r.width * k, r.height * k)
          .deflate(1);
      canvas.drawRect(rr, Paint()..color = c.withValues(alpha: 0.35));
      canvas.drawRect(
          rr,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
      final tp = TextPainter(
        text: TextSpan(text: label, style: TextStyle(color: Colors.white, fontSize: (rr.height * 0.3).clamp(7, 13))),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: rr.width);
      tp.paint(canvas, rr.center - Offset(tp.width / 2, tp.height / 2));
    }

    screen(rects.top, top, '1');
    screen(rects.bottom, bottom, '2');
    canvas.drawRRect(
      RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), const Radius.circular(6)),
      Paint()
        ..color = frame
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      old.rects != rects || old.area != area || old.frame != frame || old.top != top;
}
