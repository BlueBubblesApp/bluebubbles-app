import 'package:flutter/material.dart';
import 'package:get/get.dart';

class OldThemesDialog extends StatelessWidget {
  const OldThemesDialog(this.oldThemes, this.clearOld, {super.key});
  final List<Object> oldThemes;
  final Function() clearOld;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text("Old Themes", style: context.theme.textTheme.titleLarge),
      backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
      content: const Text("Legacy ObjectBox themes are no longer stored in the database."),
      actions: [
        TextButton(
          child: Text(
            "Close",
            style: context.theme.textTheme.bodyLarge!.copyWith(color: context.theme.colorScheme.primary),
          ),
          onPressed: () {
            clearOld();
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
