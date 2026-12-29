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

  /// When false, resizing this wrapper does not overwrite the shared persisted
  /// split ratio (used by Settings / Find My so they don't clobber the chat
  /// list's avatar-only rail width).
  final bool persistSplitRatio;

  /// When set, the phone layout keeps [right] mounted over [left] and shows it while true, so pages survive a
  /// layout switch
  final RxBool? rightOpen;

  /// When set, controls when [left] goes offstage behind [right] (defaults to [rightOpen]).
  /// Keeping [left] onstage until [right]'s route transition completes lets the left pane show
  /// through naturally during push/pop slides instead of flashing a black void.
  final RxBool? rightCovered;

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
      this.persistSplitRatio = true,
      this.rightOpen,
      this.rightCovered})
      : assert(initialRatio >= 0),
        assert(initialRatio <= 1);

  @override
  State<TabletModeWrapper> createState() => _TabletModeWrapperState();
}

class _TabletModeWrapperState extends State<TabletModeWrapper> with ThemeHelpers {
  //from 0-1
  late final RxDouble _ratio;
  final RxBool _dividerHover = false.obs;
  final RxBool _dividerDragging = false.obs;
  double? _maxWidth;
  StreamSubscription? _eventSub;
  bool _suppressNextPersist = false;

  static const double _hairlineWidth = 1.0;

  double get _width1 => max(
      min(_ratio * _maxWidth!, widget.maxWidthLeft ?? double.infinity), widget.minWidthLeft ?? double.negativeInfinity);

  double get _width2 => _maxWidth! - _width1;

  @override
  void initState() {
    super.initState();
    final saved = PrefsSvc.desktop.getSplitRatio();
    // If the persisted chat-list ratio is narrower than this pane's minimum
    // (e.g. avatar-only rail), start at initialRatio so Settings / Find My
    // auto-expand to a readable width instead of hugging the minimum edge.
    final initial = (saved != null && saved >= widget.minRatio) ? saved : widget.initialRatio;
    _ratio = RxDouble(initial.clamp(widget.minRatio, widget.maxRatio));
    _eventSub = EventDispatcherSvc.stream.listen((event) {
      if (!mounted) return;
      if (event.type == 'split-refresh') {
        final refreshed = PrefsSvc.desktop.getSplitRatio();
        if (refreshed != null) {
          _suppressNextPersist = true;
          _ratio.value = (refreshed >= widget.minRatio ? refreshed : widget.initialRatio)
              .clamp(widget.minRatio, widget.maxRatio);
          setState(() {});
        }
      } else if (event.type == 'override-split' && widget.persistSplitRatio) {
        _suppressNextPersist = true;
        _ratio.value = (event.data as double).clamp(widget.minRatio, widget.maxRatio);
        NavigationSvc.listener.refresh();
        setState(() {});
      }
    });
    _ratioSub = _ratio.listen((val) {
      _persistTimer?.cancel();
      _persistTimer = Timer(const Duration(milliseconds: 800), () async {
        if (!mounted) return;
        if (_suppressNextPersist) {
          _suppressNextPersist = false;
          return;
        }
        if (!widget.persistSplitRatio) return;
        await PrefsSvc.desktop.setSplitRatio(val);
        if (!mounted) return;
        EventDispatcherSvc.emit('split-refresh', null);
      });
    });
  }

  StreamSubscription<double>? _ratioSub;
  Timer? _persistTimer;

  @override
  void dispose() {
    _persistTimer?.cancel();
    _ratioSub?.cancel();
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
      final hideLeft = widget.rightCovered ?? rightOpen;
      return TitleBarWrapper(
        child: Stack(
          children: [
            // Offstage alone keeps the hidden pane's animations running and its focusables reachable.
            // Keep left painted until right's transition finishes covering it so slides don't show a black void.
            Obx(() => Offstage(
                  offstage: hideLeft.value,
                  child: TickerMode(
                    enabled: !hideLeft.value,
                    child: ExcludeFocus(
                      excluding: hideLeft.value,
                      child: RepaintBoundary(child: widget.left),
                    ),
                  ),
                )),
            Obx(() => IgnorePointer(ignoring: !rightOpen.value, child: widget.right)),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, BoxConstraints constraints) {
        _maxWidth = constraints.maxWidth - _hairlineWidth;
        final double hitWidth = max(widget.dividerWidth, 10.0);
        return TitleBarWrapper(
          child: SizedBox(
            width: constraints.maxWidth,
            child: Obx(() {
              final leftWidth = _width1;
              return Stack(
                children: [
                  Row(
                    children: <Widget>[
                      SizedBox(
                        width: leftWidth,
                        child: _pane(widget.left),
                      ),
                      Container(
                        width: _hairlineWidth,
                        height: constraints.maxHeight,
                        color: context.theme.colorScheme.outline.withValues(alpha: 0.4),
                      ),
                      SizedBox(
                        width: _width2,
                        child: _pane(widget.right),
                      ),
                    ],
                  ),
                  if (widget.allowResize)
                    Positioned(
                      left: leftWidth - (hitWidth - _hairlineWidth) / 2,
                      top: 0,
                      bottom: 0,
                      width: hitWidth,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        onEnter: (_) => _dividerHover.value = true,
                        onExit: (_) => _dividerHover.value = false,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onPanStart: (_) => _dividerDragging.value = true,
                          onPanEnd: (_) => _dividerDragging.value = false,
                          onPanCancel: () => _dividerDragging.value = false,
                          onPanUpdate: (DragUpdateDetails details) {
                            _suppressNextPersist = false;
                            final double minRatio = widget.minWidthLeft != null && _maxWidth! > 0
                                ? max(widget.minRatio, (widget.minWidthLeft! / _maxWidth!).clamp(0.0, widget.maxRatio))
                                : widget.minRatio;
                            final double maxRatio = widget.maxWidthLeft != null && _maxWidth! > 0
                                ? min(widget.maxRatio, (widget.maxWidthLeft! / _maxWidth!).clamp(minRatio, 1.0))
                                : widget.maxRatio;
                            final double currentRatio = (_width1 / _maxWidth!).clamp(minRatio, maxRatio);
                            _ratio.value = (currentRatio + (details.delta.dx / _maxWidth!)).clamp(minRatio, maxRatio);
                            NavigationSvc.listener.refresh();
                          },
                          child: Obx(() {
                            final active = _dividerHover.value || _dividerDragging.value;
                            return Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                curve: Curves.easeOut,
                                width: active ? widget.dividerWidth : _hairlineWidth,
                                height: constraints.maxHeight,
                                clipBehavior: Clip.hardEdge,
                                decoration: BoxDecoration(
                                  color: active ? context.theme.colorScheme.surfaceContainerHighest : Colors.transparent,
                                ),
                                child: OverflowBox(
                                  maxWidth: widget.dividerWidth,
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 120),
                                    curve: Curves.easeOut,
                                    opacity: active ? 1.0 : 0.0,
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
                                          ),
                                        ),
                                        const SizedBox(height: 20),
                                        Container(
                                          height: 4,
                                          width: 4,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(25),
                                            color: context.theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 20),
                                        Container(
                                          height: 4,
                                          width: 4,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(25),
                                            color: context.theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                ],
              );
            }),
          ),
        );
      },
    );
  }
}
