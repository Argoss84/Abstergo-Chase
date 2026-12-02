import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const discordCommunityUrl = 'https://discord.gg/BMBFQC3Haj';

Future<void> openDiscordCommunity(BuildContext context) async {
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(discordCommunityUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // Un navigateur indisponible ne doit pas interrompre la partie.
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Impossible d’ouvrir Discord. Réessayez plus tard.'),
      ),
    );
  }
}

class DiscordCommunityLink extends StatelessWidget {
  const DiscordCommunityLink({super.key, this.afterGame = false});

  final bool afterGame;

  @override
  Widget build(BuildContext context) {
    if (afterGame) {
      return TextButton.icon(
        onPressed: () => openDiscordCommunity(context),
        icon: const Icon(Icons.groups_outlined),
        label: const Text('Rejouer avec la communauté'),
      );
    }
    return ListTile(
      leading: const Icon(Icons.groups_outlined),
      title: const Text('Communauté Discord'),
      subtitle: const Text('Trouvez des joueurs près de chez vous.'),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => openDiscordCommunity(context),
    );
  }
}
