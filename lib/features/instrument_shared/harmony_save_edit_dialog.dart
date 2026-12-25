library;

import 'package:material_ui/material_ui.dart';

import '../../schema/rules/save_system_rules.dart' show isValidSaveName;
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';

enum HarmonySharedSaveEditChoice { updateAllPlacements, saveCopy }

Future<HarmonySharedSaveEditChoice?> showHarmonySharedSaveEditChoice(
  BuildContext context, {
  required String saveName,
  required int placementCount,
}) => showStudioDialog<HarmonySharedSaveEditChoice>(
  context: context,
  builder: (dialogContext) => MuzicianDialog(
    title: 'This chord is used in multiple places',
    content: Text(
      '“$saveName” is linked to $placementCount Harmony blocks. '
      'Update all placements, or save a copy to the Library and leave the '
      'existing blocks unchanged.',
    ),
    actions: [
      MuzicianDialogButton(
        'Cancel',
        onPressed: () => Navigator.of(dialogContext).pop(),
      ),
      MuzicianDialogButton(
        'Save a copy to Library…',
        buttonKey: const Key('createStandaloneHarmonySave'),
        onPressed: () =>
            Navigator.of(dialogContext)
                .pop(HarmonySharedSaveEditChoice.saveCopy),
      ),
      MuzicianDialogButton(
        'Update all placements',
        buttonKey: const Key('updateAllHarmonyPlacements'),
        emphasis: MuzicianDialogEmphasis.primary,
        onPressed: () =>
            Navigator.of(dialogContext)
                .pop(HarmonySharedSaveEditChoice.updateAllPlacements),
      ),
    ],
  ),
);

Future<String?> showHarmonySaveCopyDialog(
  BuildContext context, {
  required String initialName,
}) => showStudioDialog<String>(
  context: context,
  builder: (_) => _HarmonySaveCopyDialog(initialName: initialName),
);

class _HarmonySaveCopyDialog extends StatefulWidget {
  const _HarmonySaveCopyDialog({required this.initialName});

  final String initialName;

  @override
  State<_HarmonySaveCopyDialog> createState() => _HarmonySaveCopyDialogState();
}

class _HarmonySaveCopyDialogState extends State<_HarmonySaveCopyDialog> {
  late final TextEditingController _controller;
  late bool _isValid;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
    _isValid = isValidSaveName(_controller.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MuzicianDialog(
    title: 'Save a copy to Library',
    content: TextField(
      key: const Key('standaloneHarmonySaveNameField'),
      controller: _controller,
      autofocus: true,
      maxLength: 80,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(labelText: 'Save name'),
      onChanged: (value) => setState(() => _isValid = isValidSaveName(value)),
      onSubmitted: (_) {
        if (_isValid) Navigator.of(context).pop(_controller.text.trim());
      },
    ),
    actions: [
      MuzicianDialogButton(
        'Cancel',
        onPressed: () => Navigator.of(context).pop(),
      ),
      MuzicianDialogButton(
        'Save copy',
        buttonKey: const Key('confirmStandaloneHarmonySave'),
        emphasis: MuzicianDialogEmphasis.primary,
        onPressed: _isValid
            ? () => Navigator.of(context).pop(_controller.text.trim())
            : null,
      ),
    ],
  );
}

Widget harmonyLinkedSaveButton({
  required String saveName,
  required VoidCallback onPressed,
}) => Builder(
  builder: (context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Semantics(
      button: true,
      label: 'Update linked save $saveName',
      child: OutlinedButton.icon(
        key: const Key('updateLinkedSaveButton'),
        onPressed: onPressed,
        icon: const Icon(Icons.sync),
        label: Text('Update linked save · $saveName'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          foregroundColor: StudioPalette.of(context).sky,
        ),
      ),
    ),
  ),
);
