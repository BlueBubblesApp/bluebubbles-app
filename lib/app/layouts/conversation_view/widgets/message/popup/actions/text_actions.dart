import 'package:bluebubbles/app/components/custom_text_editing_controllers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_action_context.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/bubble_text_selection.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/share.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

void openLink(MessagePopupActionContext ctx) {
  final String? url = ctx.part.url;
  MethodChannelSvc.actions.openBrowser(link: (url ?? ctx.part.text) ?? '');
  ctx.popDetails();
}

void copyText(MessagePopupActionContext ctx) {
  final part = ctx.part;
  Clipboard.setData(ClipboardData(text: part.fullText));
  MentionTextEditingController.rememberPartCopy(part);
  ctx.popDetails();
  showCopiedToast("Copied to clipboard");
}

void copySelected(MessagePopupActionContext ctx, BubbleSelection selection) {
  selection.copy();
  ctx.popDetails();
  showCopiedToast("Copied to clipboard");
}

void shareSelected(MessagePopupActionContext ctx, BubbleSelection selection) {
  Share.text(selection.text);
  ctx.popDetails();
}

void copySelection(MessagePopupActionContext ctx) {
  showBBDialog(
    context: ctx.context,
    title: "Copy Selection",
    content: SelectableText(ctx.part.fullText, style: Theme.of(ctx.context).extension<BubbleText>()!.bubbleText),
  );
}
