import 'dart:async';
import 'dart:math';

import 'package:bluebubbles/helpers/ui/theme_helpers.dart';
import 'package:bluebubbles/app/wrappers/titlebar_wrapper.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class TabletModeWrapper extends StatefulWidget {
  final Widget left;
  final Widget right;
  final double initialRatio;
  final double dividerWidth;
  final double minRatio;
  final double maxRatio;
  final bool allowResize;
  final double? minWidthLeft;
  final double? maxWidthLeft;

  /// When set, the phone layout keeps [right] mounted over [left] and shows it while true, so pages survive a
  /// layout switch
  final RxBool? rightOpen;

  const TabletModeWrapper(
      {super.key,
      required this.left,
      required this.right,
      this.initialRatio = 0.5,
      this.allowResize = true,
      this.dividerWidth = 7.0,
      this.minRatio = 0,
      this.maxRatio = 0,
      this.minWidthLeft,
      this.maxWidthLeft,
      this.rightOpen})
      : assert(initialRatio >= 0),
        assert(initialRatio <= 1);

  @override
  State<TabletModeWrapper> createState() => _TabletModeWrapperState();
}

class _TabletModeWrapperState extends State<TabletModeWrapper> with ThemeHelpers {
  //from 0-1
  late final RxDouble _ratio;
  double? _maxWidth;
  StreamSubscription? _eventSub;

  double get _width1 => max(
      min(_ratio * _maxWidth!, widget.maxWidthLeft ?? double.infinity), widget.minWidthLeft ?? double.negativeInfinity);

  double get _width2 => _maxWidth! - _width1;

  @override
  void initState() {
    super.initState();
    _ratio =
        RxDouble((PrefsSvc.desktop.getSplitRatio() ?? widget.initialRatio).clamp(widget.minRatio, widget.maxRatio));
    _eventSub = EventDispatcherSvc.stream.listen((event) {
      if (!mounted) return;
      if (event.type == 'split-refresh') {
        _ratio.value = PrefsSvc.desktop.getSplitRatio() ?? _ratio.value;
        setState(() {});
      } else if (event.type == 'override-split') {
        _ratio.value = event.data;
        setState(() {});
      }
    });
    debounce<double>(_ratio, (val) async {
      await PrefsSvc.desktop.setSplitRatio(val);
      EventDispatcherSvc.emit('split-refresh', null);
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }

  /// A route's modal barrier hides everything painted before it from screen readers. The boundary keeps that to its own
  /// pane, or the right one would hide the left, and the framework would retry the left's updates every frame.
  Widget _pane(Widget child) => Semantics(container: true, child: child);

  @override
  Widget build(BuildContext context) {
    if (!showAltLayout) {
      final rightOpen = widget.rightOpen;
      if (rightOpen == null) return TitleBarWrapper(child: widget.left);
      return TitleBarWrapper(
        child: Stack(
          children: [
            // Offstage alone keeps the hidden pane's animations running and its focusables reachable
            Obx(() => Offstage(
                  offstage: rightOpen.value,
                  child: TickerMode(
                    enabled: !rightOpen.value,
                    child: ExcludeFocus(excluding: rightOpen.value, child: widget.left),
                  ),
                )),
            Obx(() => IgnorePointer(ignoring: !rightOpen.value, child: widget.right)),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, BoxConstraints constraints) {
        _maxWidth = constraints.maxWidth - widget.dividerWidth;
        return TitleBarWrapper(
          child: SizedBox(
            width: constraints.maxWidth,
            child: Obx(() => Row(
                  children: <Widget>[
                    SizedBox(
                      width: _width1,
                      child: _pane(widget.left),
                    ),
                    (widget.allowResize)
                        ? MouseRegion(
                            cursor: SystemMouseCursors.resizeLeftRight,
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              child: Container(
                                color: context.theme.colorScheme.surfaceContainerHighest,
                                width: widget.dividerWidth,
                                height: constraints.maxHeight,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                        height: 4,
                                        width: 4,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(25),
                                          color: context.theme.colorScheme.onSurfaceVariant,
                                        )),
                                    const SizedBox(height: 20),
                                    Container(
                                        height: 4,
                                        width: 4,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(25),
                                          color: context.theme.colorScheme.onSurfaceVariant,
                                        )),
                                    const SizedBox(height: 20),
                                    Container(
                                        height: 4,
                                        width: 4,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(25),
                                          color: context.theme.colorScheme.onSurfaceVariant,
                                        )),
                                  ],
                                ),
                              ),
                              onPanUpdate: (DragUpdateDetails details) {
                                _ratio.value = (_ratio.value + (details.delta.dx / _maxWidth!))
                                    .clamp(widget.minRatio, widget.maxRatio);
                                NavigationSvc.listener.refresh();
                              },
                            ),
                          )
                        : Container(
                            width: widget.dividerWidth,
                            height: constraints.maxHeight,
                            color: context.theme.colorScheme.surfaceContainerHighest),
                    SizedBox(
                      width: _width2,
                      child: _pane(widget.right),
                    ),
                  ],
                )),
          ),
        );
      },
    );
  }
}
