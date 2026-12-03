import 'package:broken_veil_protocol/features/ads/application/ads_controller.dart';
import 'package:broken_veil_protocol/features/auth/application/cognito_auth_controller.dart';
import 'package:broken_veil_protocol/shared/widgets/app_page_body.dart';
import 'package:broken_veil_protocol/shared/widgets/privacy_links.dart';
import 'package:flutter/material.dart';

class AdsStartupPage extends StatefulWidget {
  const AdsStartupPage({super.key, required this.ads, required this.auth});

  static const routePath = '/privacy-startup';
  final AdsController ads;
  final CognitoAuthController auth;

  @override
  State<AdsStartupPage> createState() => _AdsStartupPageState();
}

class _AdsStartupPageState extends State<AdsStartupPage> {
  bool _busy = false;
  bool _tooYoung = false;

  Future<void> _choose(AdsAudience choice) async {
    if (_busy || widget.auth.isInitializing) return;
    final ads = widget.ads;
    final epoch = ads.generation + 1;
    setState(() => _busy = true);
    try {
      await ads.selectAudience(choice);
      if (!mounted || epoch != ads.generation) return;
      if (choice == AdsAudience.under13) {
        if (widget.auth.isAuthenticated) await widget.auth.signOut();
        if (mounted) setState(() => _tooYoung = true);
      } else if (ads.error == null) {
        ads.finishStartup();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.ads, widget.auth]),
    builder: (context, _) {
      final loading = _busy || widget.auth.isInitializing;
      final failed = widget.ads.error != null;
      return Scaffold(
        appBar: AppBar(title: const Text('Broken Veil Protocol')),
        body: AppPageBody(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSectionHeading(
                      title: _tooYoung
                          ? 'À partir de 13 ans'
                          : 'Votre tranche d’âge',
                      subtitle: _tooYoung
                          ? 'Broken Veil Protocol est réservé aux personnes de 13 ans et plus.'
                          : 'Aucune date de naissance n’est demandée. Ce choix reste dans l’application pendant cette session.',
                      icon: Icons.privacy_tip_outlined,
                    ),
                    const SizedBox(height: 24),
                    if (loading) ...[
                      const Center(child: CircularProgressIndicator()),
                      const SizedBox(height: 16),
                      Text(
                        _busy
                            ? 'Préparation des choix de confidentialité…'
                            : 'Chargement…',
                        textAlign: TextAlign.center,
                      ),
                    ] else if (_tooYoung) ...[
                      OutlinedButton(
                        onPressed: () => setState(() => _tooYoung = false),
                        child: const Text('Corriger ma réponse'),
                      ),
                    ] else if (failed) ...[
                      AppNotice(
                        message:
                            '${widget.ads.error!} Vous pouvez continuer sans publicité.',
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: () => _choose(AdsAudience.age16plus),
                        child: const Text('Réessayer'),
                      ),
                      TextButton(
                        onPressed: widget.ads.finishStartup,
                        child: const Text('Continuer sans publicité'),
                      ),
                    ] else ...[
                      for (final (value, label) in [
                        (AdsAudience.under13, 'Moins de 13 ans'),
                        (AdsAudience.age13to15, '13 à 15 ans'),
                        (AdsAudience.age16plus, '16 ans ou plus'),
                      ]) ...[
                        OutlinedButton(
                          onPressed: () => _choose(value),
                          child: Text(label),
                        ),
                        const SizedBox(height: 8),
                      ],
                      TextButton(
                        onPressed: widget.ads.finishStartup,
                        child: const Text('Plus tard'),
                      ),
                    ],
                    const SizedBox(height: 16),
                    const PrivacyLinks(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
