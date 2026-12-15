import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_media_session/flutter_media_session.dart';

enum AudioSourceType {
  soundHelix('Official', 'https://www.soundhelix.com/examples/mp3'),
  wyrin('CDN', 'https://static.wyrin.dev');

  final String label;
  final String baseUrl;
  const AudioSourceType(this.label, this.baseUrl);
}

enum ActionSlotLayoutMode {
  symmetrical('Symmetrical'),
  sequential('Sequential');

  final String label;
  const ActionSlotLayoutMode(this.label);
}

class SettingsPanel extends StatelessWidget {
  final bool active;
  final VoidCallback onActivate;
  final VoidCallback onDeactivate;
  final Set<MediaAction>? availableActions;
  final void Function(Set<MediaAction>) onActionsChanged;
  final ActionSlotLayoutMode layoutMode;
  final ValueChanged<ActionSlotLayoutMode> onLayoutModeChanged;
  final MediaAction shuffleAction;
  final MediaAction repeatAction;
  final bool handlesInterruptions;
  final void Function(bool) onHandleInterruptionsChanged;
  final bool pauseWhenDucked;
  final void Function(bool) onPauseWhenDuckedChanged;
  final bool backgroundKeepAlive;
  final void Function(bool) onBackgroundKeepAliveChanged;
  final AudioSourceType audioSource;
  final ValueChanged<AudioSourceType> onAudioSourceChanged;

  const SettingsPanel({
    super.key,
    required this.active,
    required this.onActivate,
    required this.onDeactivate,
    required this.availableActions,
    required this.onActionsChanged,
    required this.layoutMode,
    required this.onLayoutModeChanged,
    required this.shuffleAction,
    required this.repeatAction,
    required this.handlesInterruptions,
    required this.onHandleInterruptionsChanged,
    required this.pauseWhenDucked,
    required this.onPauseWhenDuckedChanged,
    required this.backgroundKeepAlive,
    required this.onBackgroundKeepAliveChanged,
    required this.audioSource,
    required this.onAudioSourceChanged,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Center(
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                label: Text('Active'),
                icon: Icon(Icons.sensors),
              ),
              ButtonSegment(
                value: false,
                label: Text('Inactive'),
                icon: Icon(Icons.sensors_off),
              ),
            ],
            selected: {active},
            onSelectionChanged: (set) {
              final val = set.first;
              if (val != active) val ? onActivate() : onDeactivate();
            },
          ),
        ),
        const SizedBox(height: 32),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: active
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      "System Control Actions",
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilterChip(
                          label: const Text("All"),
                          selected: availableActions?.length == 10,
                          onSelected: (selected) {
                            if (selected) {
                              onActionsChanged({
                                MediaAction.play,
                                MediaAction.pause,
                                MediaAction.skipToNext,
                                MediaAction.skipToPrevious,
                                MediaAction.seekTo,
                                MediaAction.stop,
                                MediaAction.rewind,
                                MediaAction.fastForward,
                                shuffleAction,
                                repeatAction,
                              });
                            } else {
                              onActionsChanged({});
                            }
                          },
                        ),
                        for (final action in [
                          MediaAction.play,
                          MediaAction.pause,
                          MediaAction.skipToNext,
                          MediaAction.skipToPrevious,
                          MediaAction.seekTo,
                          MediaAction.stop,
                          MediaAction.rewind,
                          MediaAction.fastForward,
                          shuffleAction,
                          repeatAction,
                        ])
                          _singleActionChip(action),
                      ],
                    ),
                    if (!kIsWeb && Platform.isAndroid) ...[
                      const SizedBox(height: 16),
                      const Divider(),
                      const SizedBox(height: 16),
                      SwitchListTile(
                        title: const Text("Handle Audio Focus"),
                        subtitle: const Text(
                            "Automatically pause during phone calls or when other apps play audio"),
                        value: handlesInterruptions,
                        onChanged: onHandleInterruptionsChanged,
                      ),
                      SwitchListTile(
                        title: const Text("Pause for Navigation Prompts"),
                        subtitle: const Text(
                            "For spoken content: pause instead of lowering the volume. Needs Handle Audio Focus."),
                        value: handlesInterruptions && pauseWhenDucked,
                        onChanged: handlesInterruptions
                            ? onPauseWhenDuckedChanged
                            : null,
                      ),
                    ],
                    if (kIsWeb || !Platform.isIOS) ...[
                      if (kIsWeb || !Platform.isAndroid) ...[
                        const SizedBox(height: 16),
                        const Divider(),
                        const SizedBox(height: 16),
                      ],
                      SwitchListTile(
                        title: const Text("Background Keep-Alive"),
                        subtitle: Text(kIsWeb
                            ? "Request a Screen Wake Lock while this tab is visible"
                            : "Keep device awake during off-device playback (such as casting)"),
                        value: backgroundKeepAlive,
                        onChanged: onBackgroundKeepAliveChanged,
                      ),
                    ],
                  ],
                )
              : const SizedBox.shrink(),
        ),
        if (!kIsWeb && Platform.isAndroid) ...[
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          Text(
            "Action Slot Layout",
            style: textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            active
                ? "Configures notification button order (takes effect on next interaction)"
                : "Initial layout mode configured when the session activates",
            style: textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).hintColor),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Center(
            child: SegmentedButton<ActionSlotLayoutMode>(
              segments: const [
                ButtonSegment(
                  value: ActionSlotLayoutMode.symmetrical,
                  label: Text('Symmetrical'),
                  icon: Icon(Icons.sync_alt),
                ),
                ButtonSegment(
                  value: ActionSlotLayoutMode.sequential,
                  label: Text('Sequential'),
                  icon: Icon(Icons.format_list_numbered),
                ),
              ],
              selected: {layoutMode},
              onSelectionChanged: (set) => onLayoutModeChanged(set.first),
            ),
          ),
        ],
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text("Audio Source"),
          trailing: SegmentedButton<AudioSourceType>(
            segments: const [
              ButtonSegment(
                value: AudioSourceType.soundHelix,
                label: Text('Official'),
              ),
              ButtonSegment(
                value: AudioSourceType.wyrin,
                label: Text('CDN'),
              ),
            ],
            selected: {audioSource},
            onSelectionChanged: (set) {
              onAudioSourceChanged(set.first);
            },
          ),
        ),
      ],
    );
  }

  Widget _singleActionChip(MediaAction action) {
    final isSelected =
        availableActions?.any((a) => a.name == action.name) ?? false;

    return FilterChip(
      label: Text(action.name),
      selected: isSelected,
      onSelected: (selected) {
        final newActions = Set<MediaAction>.from(availableActions ?? {});
        if (selected) {
          if (action.name == 'shuffle') {
            newActions.add(shuffleAction);
          } else if (action.name == 'repeat') {
            newActions.add(repeatAction);
          } else {
            newActions.add(action);
          }
        } else {
          newActions.removeWhere((a) => a.name == action.name);
        }
        onActionsChanged(newActions);
      },
    );
  }
}
