import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// What a bubble is filled with, and the text colour that goes on it: the colour half of native Messages'
/// `CKBalloonDescriptor_t`, kept apart from [BubbleStyle] so a colour change (sending finished, selection, a contact
/// colour) repaints without reclipping.
///
/// Text bubbles get theirs from [BubbleFill.forPart], which holds the rules. Widgets that only need one side of them
/// (quoted previews, interactive cards, tapbacks) use [receivedColor] / [receivedColorOf] / [senderColors] /
/// [defaultTextColor] instead of reading [BubbleColors] themselves.
///
/// These read the colorful-bubbles setting and the sender's contact colour, both reactive: call them inside an `Obx`.
/// The foreground color a bubble draws its text in when the bubble is not the
/// default incoming surface, so content embedded inside the bubble can match.
class BubbleForegroundScope extends InheritedWidget {
  const BubbleForegroundScope({super.key, required this.color, required super.child});

  final Color color;

  static Color? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BubbleForegroundScope>()?.color;

  @override
  bool updateShouldNotify(BubbleForegroundScope oldWidget) => oldWidget.color != color;
}

@immutable
class BubbleFill {
  const BubbleFill(this.colors, {this.foreground});

  /// No fill (big emoji), with the theme's text colour.
  static const none = BubbleFill([]);

  /// Empty: no fill. One: solid. Two: a gradient from the bottom up.
  final List<Color> colors;

  /// The text colour, or null for the theme's own ([defaultTextColor]).
  final Color? foreground;

  /// The decoration to draw this fill with, or null when there's none.
  BoxDecoration? get decoration => switch (colors.length) {
        0 => null,
        1 => BoxDecoration(color: colors.first),
        _ => BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.bottomCenter,
              end: AlignmentDirectional.topCenter,
              colors: colors,
            ),
          ),
      };

  /// The fill of a text bubble of [state]'s message. [selected] is selection mode, which only Material and Samsung
  /// highlight this way: pass false on iOS.
  factory BubbleFill.forPart(BuildContext context, MessageState state, {required bool selected}) {
    final fill = _forMessage(context, state, selected: selected);
    // Big emoji draw no bubble, but keep the text colour
    return state.message.isBigEmoji ? BubbleFill(const [], foreground: fill.foreground) : fill;
  }

  static BubbleFill _forMessage(BuildContext context, MessageState state, {required bool selected}) {
    final scheme = context.theme.colorScheme;
    if (selected) return BubbleFill([scheme.tertiaryContainer], foreground: scheme.onTertiaryContainer);
    final scheduled = scheduledOutline(context, state);
    if (scheduled != null) {
      // Opaque, so it reads on a wallpaper
      return BubbleFill([Color.alphaBlend(scheduled.withValues(alpha: 0.12), scheme.surface)],
          foreground: scheme.onSurface);
    }
    if (state.isFromMe.value) {
      return BubbleFill([
        sentColor(context, iMessage: state.message.chat.target?.isIMessage ?? true, sending: state.isSending.value),
      ]);
    }
    final sender = senderColors(state);
    if (sender != null) return BubbleFill(sender, foreground: sender.first.oppositeLightenOrDarken(90));
    return BubbleFill([receivedColor(context)]);
  }

  /// The edge colour of a Send Later message's bubble (see `ScheduledBubbleOutline`): the sent colour while it waits,
  /// the error colour once refused, null for every other message.
  static Color? scheduledOutline(BuildContext context, MessageState state) {
    if (state.isRefusedSendLater) return context.theme.colorScheme.error;
    if (!state.isPendingSendLater) return null;
    return sentColor(context, iMessage: state.message.chat.target?.isIMessage ?? true);
  }

  /// A sent bubble's colour: the chat's iMessage / SMS colour, darker while [sending].
  static Color sentColor(BuildContext context, {required bool iMessage, bool sending = false}) =>
      context.theme.colorScheme.bubble(context, iMessage).darkenAmount(sending ? 0.2 : 0);

  /// The theme's received-bubble colour, ignoring contact colours.
  static Color receivedColor(BuildContext context) =>
      (context.theme.extensions[BubbleColors] as BubbleColors?)?.receivedBubbleColor ??
      context.theme.colorScheme.surfaceContainerHighest;

  /// A received bubble's solid colour for [state]'s sender: their contact colour with colorful bubbles on, otherwise
  /// [receivedColor].
  static Color receivedColorOf(BuildContext context, MessageState state) =>
      senderColors(state)?.first ?? receivedColor(context);

  /// The colorful-bubbles gradient for [state]'s sender (bottom first), or null when the setting is off or the message
  /// is from me. A contact colour wins over the one derived from the address.
  static List<Color>? senderColors(MessageState state) {
    if (!SettingsSvc.settings.colorfulBubbles.value || state.message.isFromMe!) return null;
    final colorStr = state.sender?.color.value;
    if (colorStr == null) return toColorGradient(state.sender?.handle.address);
    final color = HexColor(colorStr);
    return [color, color.lightenAmount(0.075)];
  }

  /// The theme's text colour for a sent or received bubble.
  static Color defaultTextColor(BuildContext context, {required bool isFromMe, required bool iMessage}) => isFromMe
      ? context.theme.colorScheme.onBubble(context, iMessage)
      : (context.theme.extensions[BubbleColors] as BubbleColors?)?.onReceivedBubbleColor ??
          context.theme.colorScheme.onSurfaceVariant;

  @override
  bool operator ==(Object other) =>
      other is BubbleFill && other.foreground == foreground && listEquals(other.colors, colors);

  @override
  int get hashCode => Object.hash(Object.hashAll(colors), foreground);

  @override
  String toString() => 'BubbleFill($colors, text: $foreground)';
}
