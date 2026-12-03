import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class PrivacyLinks extends StatelessWidget {
  const PrivacyLinks({super.key, this.includeDeletion = false});

  static const website = 'https://brokenveilprotocol.fr';
  final bool includeDeletion;

  Future<void> _open(BuildContext context, String path) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse('$website/$path'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // A browser failure must not interrupt account access or gameplay.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible d’ouvrir le lien. Réessayez plus tard.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      TextButton(
        onPressed: () => _open(context, 'privacy.html'),
        child: const Text('Politique de confidentialité'),
      ),
      if (includeDeletion)
        TextButton(
          onPressed: () => _open(context, 'account-deletion.html'),
          child: const Text('Demander la suppression de mes données'),
        ),
    ],
  );
}
