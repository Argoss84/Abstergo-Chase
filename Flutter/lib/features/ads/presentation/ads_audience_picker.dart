import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/features/ads/application/ads_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> chooseAdsAudience(BuildContext context, WidgetRef ref) async {
  final ads = ref.read(adsControllerProvider);
  final epoch = ads.generation;
  final choice = await showDialog<AdsAudience>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Votre tranche d’âge'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Text(
            'Aucune date de naissance n’est demandée. Ce choix reste dans l’application pendant cette session.',
          ),
        ),
        for (final (value, label) in [
          (AdsAudience.under13, 'Moins de 13 ans'),
          (AdsAudience.age13to15, '13 à 15 ans'),
          (AdsAudience.age16plus, '16 ans ou plus'),
        ])
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            onPressed: () => Navigator.pop(context, value),
            child: Text(label),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Text('Plus tard'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted || epoch != ads.generation) return;
  if (choice == AdsAudience.under13) {
    await ads.selectAudience(choice);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Le jeu est réservé aux personnes de 13 ans et plus.'),
      ),
    );
    await ref.read(authControllerProvider).signOut();
    return;
  }
  await ads.selectAudience(choice);
}
