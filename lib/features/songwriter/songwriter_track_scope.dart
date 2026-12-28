/// Where a choice made for a track counts: the section it was opened from, or
/// every section that has the track.
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/studio_theme.dart';

/// *This section* and *Whole song*, one of them on. A track that is in one
/// section only has nothing to choose, and its sheets leave this out.
class TrackScopeChoice extends StatelessWidget {
  const TrackScopeChoice({
    super.key,
    required this.wholeSong,
    required this.onChanged,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
  });

  final EdgeInsets padding;
  final bool wholeSong;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final (value, id, label) in [
            (false, 'section', 'This section'),
            (true, 'song', 'Whole song'),
          ])
            Semantics(
              inMutuallyExclusiveGroup: true,
              selected: value == wholeSong,
              child: OutlinedButton(
                key: Key('trackScope_$id'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: value == wholeSong
                      ? palette.sky
                      : palette.textPrimary,
                  backgroundColor: value == wholeSong
                      ? palette.sky.withValues(alpha: 0.12)
                      : null,
                  side: BorderSide(
                    color: value == wholeSong
                        ? palette.sky
                        : palette.glassBorder,
                  ),
                ),
                onPressed: () => onChanged(value),
                child: Text(label),
              ),
            ),
        ],
      ),
    );
  }
}
