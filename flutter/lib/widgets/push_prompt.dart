import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/services/push/push_gateway.dart';
import 'package:ru_project/services/push/push_service.dart';

/// Safari sur iPhone n'autorise les push que sur les sites installés.
const String kPushHomeScreenHelp =
    'Pour recevoir les notifications sur iPhone, ajoute MonCampus à l\'écran '
    'd\'accueil : bouton Partager, puis « Sur l\'écran d\'accueil ».';

/// Bandeau masquable proposant d'activer les notifications. N'apparaît que
/// sur navigateur, où la demande doit partir d'un clic.
class PushPrompt extends StatelessWidget {
  const PushPrompt({super.key});

  @override
  Widget build(BuildContext context) {
    final push = context.watch<PushService?>();
    if (push == null || !push.showPrompt) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final needsHomeScreen = push.status == PushStatus.needsHomeScreen;
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                needsHomeScreen
                    ? kPushHomeScreenHelp
                    : 'Être prévenu des messages, même appli fermée ?',
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer),
              ),
            ),
            if (!needsHomeScreen)
              TextButton(
                onPressed: push.enable,
                child: const Text('Activer'),
              ),
            IconButton(
              tooltip: 'Masquer',
              icon: const Icon(Icons.close, size: 18),
              onPressed: push.dismissPrompt,
            ),
          ],
        ),
      ),
    );
  }
}
