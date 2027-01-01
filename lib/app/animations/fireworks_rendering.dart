import 'package:bluebubbles/app/animations/fireworks_classes.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class Fireworks extends LeafRenderObjectWidget {
  const Fireworks({
    super.key,
    required this.controller,
  });

  /// The controller that manages the fireworks and tells the render box what
  /// and when to paint.
  final FireworkController controller;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderFireworks(
      controller: controller,
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderFireworks renderObject) {
    renderObject.controller = controller;
  }
}

class RenderFireworks extends RenderBox {
  RenderFireworks({
    required this._controller,
  });

  /// The controller that manages the fireworks and tells the render box what
  /// and when to paint.
  FireworkController get controller => _controller;
  FireworkController _controller;

  set controller(FireworkController value) {
    if (controller == value) return;

    // Detach old controller.
    _controller.removeListener(_handleControllerUpdate);
    _controller = value;

    // Attach new controller.
    controller.addListener(_handleControllerUpdate);
  }

  @override
  void attach(covariant PipelineOwner owner) {
    super.attach(owner);

    controller.addListener(_handleControllerUpdate);
  }

  @override
  void detach() {
    controller.removeListener(_handleControllerUpdate);

    super.detach();
  }

  void _handleControllerUpdate() {
    markNeedsPaint();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    return constraints.biggest;
  }

  @override
  bool hitTestSelf(Offset position) {
    return size.contains(position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..clipRect(offset & size)
      ..translate(offset.dx, offset.dy);

    _drawFireworks(canvas);

    canvas.restore();
  }

  void _drawFireworks(Canvas canvas) {
    for (final rocket in controller.rockets) {
      final paint = Paint()
        ..color = HSVColor.fromAHSV(1, rocket.hue, 1, rocket.brightness).toColor()
        ..strokeWidth = rocket.size
        ..style = PaintingStyle.stroke;

      canvas.drawPath(
        Path()
          ..moveTo(
            rocket.trailPoints.last.x,
            rocket.trailPoints.last.y,
          )
          ..lineTo(
            rocket.position.x,
            rocket.position.y,
          ),
        paint,
      );
    }

    if (controller.particles.isEmpty) return;

    // Particles lighten what's under them. A draw with a blend mode that reads the pixels under it (screen, and
    // every mode after modulate) costs far more than a plain one, too much for hundreds of particles a frame.
    // So they add up in a layer of their own, and only the layer is screened onto what's under it.
    canvas.saveLayer(Offset.zero & size, Paint()..blendMode = BlendMode.screen);
    for (final particle in controller.particles) {
      canvas.drawPath(
        Path()
          ..moveTo(
            particle.trailPoints.last.x,
            particle.trailPoints.last.y,
          )
          ..lineTo(
            particle.position.x,
            particle.position.y,
          ),
        Paint()
          ..color = HSVColor.fromAHSV(particle.alpha, particle.saturation != null ? particle.hue : particle.hue % 360,
                  particle.saturation ?? 1, particle.brightness)
              .toColor()
          ..blendMode = BlendMode.plus
          ..strokeWidth = particle.size
          ..style = PaintingStyle.stroke,
      );
    }
    canvas.restore();
  }
}
