import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/services/push/push_gateway.dart';
import 'package:ru_project/services/push/push_service.dart';
import 'package:ru_project/widgets/push_prompt.dart';

/// Section « Notifications » des réglages, propre à cet appareil.
class PushSettingsSection extends StatefulWidget {
  const PushSettingsSection({super.key});

  @override
  State<PushSettingsSection> createState() => _PushSettingsSectionState();
}

class _PushSettingsSectionState extends State<PushSettingsSection> {
  @override
  void initState() {
    super.initState();
    // L'autorisation a pu changer dans les réglages du système.
    context.read<PushService?>()?.refresh();
  }

  Future<void> _save(Future<bool> saving) async {
    if (await saving || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Échec de la mise à jour')),
    );
  }

  List<Widget> _content(PushService push) {
    Widget text(String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(value),
        );
    switch (push.status) {
      case PushStatus.granted:
        return [
          SwitchListTile(
            title: const Text('Messages privés'),
            value: push.messagesEnabled,
            onChanged: (value) => _save(push.setPreferences(messages: value)),
          ),
          SwitchListTile(
            title: const Text('Demandes d\'ami'),
            value: push.friendsEnabled,
            onChanged: (value) => _save(push.setPreferences(friends: value)),
          ),
        ];
      case PushStatus.notAsked:
        return [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: OutlinedButton(
              onPressed: push.enable,
              child: const Text('Activer'),
            ),
          ),
        ];
      case PushStatus.denied:
        return [
          text('Les notifications sont bloquées. Autorise-les dans les '
              'réglages de ton téléphone ou de ton navigateur.'),
        ];
      case PushStatus.needsHomeScreen:
        return [text(kPushHomeScreenHelp)];
      case PushStatus.unsupported:
        return [
          text('Les notifications ne sont pas disponibles sur cet appareil.'),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final push = context.watch<PushService?>();
    if (push == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
          child: Text('Notifications',
              style: Theme.of(context).textTheme.titleMedium),
        ),
        ..._content(push),
      ],
    );
  }
}
