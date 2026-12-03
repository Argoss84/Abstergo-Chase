import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/features/ads/presentation/ads_audience_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AdPrivacyTile extends ConsumerWidget {
  const AdPrivacyTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ads = ref.watch(adsControllerProvider);
    if (!ads.config.isConfigured) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: ads,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Votre tranche d’âge'),
            subtitle: const Text(
              'Renseigner ou corriger ce choix pour cette session.',
            ),
            onTap: () => chooseAdsAudience(context, ref),
          ),
          if (ads.audienceAllowsAds)
            Card(
              child: ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text('Confidentialité des publicités'),
                subtitle: Text(
                  ads.error ??
                      (ads.privacyOptionsRequired
                          ? 'Consulter ou modifier vos choix publicitaires.'
                          : 'Aucun choix supplémentaire n’est requis actuellement.'),
                ),
                onTap: () async {
                  await ads.initialize();
                  if (ads.privacyOptionsRequired) {
                    await ads.showPrivacyOptions();
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}
