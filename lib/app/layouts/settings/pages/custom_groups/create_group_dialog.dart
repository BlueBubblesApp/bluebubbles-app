import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/material.dart';

/// Name-entry dialog reused by both the "create new group" and "rename
/// group" flows. Returns the entered name, or null if cancelled.
Future<String?> showCreateGroupDialog(BuildContext context, {String? initialName}) => showBBTextInputDialog(
  context,
  title: initialName == null ? "New Group" : "Rename Group",
  label: "Group Name",
  initialText: initialName,
  textCapitalization: TextCapitalization.words,
);
