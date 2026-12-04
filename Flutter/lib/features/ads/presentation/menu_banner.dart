import 'dart:async';

import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/features/ads/presentation/ads_audience_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class MenuBanner extends ConsumerStatefulWidget {
  const MenuBanner({super.key});

  @override
  ConsumerState<MenuBanner> createState() => _MenuBannerState();
}

class _MenuBannerState extends ConsumerState<MenuBanner> {
  BannerAd? _banner;
  bool _loaded = false;
  int? _width;
  int _request = 0;
  int _consentGeneration = -1;

  Future<void> _load(int width, int generation) async {
    final controller = ref.read(adsControllerProvider);
    if (!controller.canRequestAds || !ref.read(playBillingProvider).canShowAds || generation != controller.generation) {
      return;
    }
    final request = ++_request;
    final oldBanner = _banner;
    _banner = null;
    _loaded = false;
    await oldBanner?.dispose();
    try {
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
      if (!mounted || request != _request || size == null) return;
      final ads = ref.read(adsControllerProvider);
      if (!ads.canRequestAds || generation != ads.generation) return;
      final banner = BannerAd(
        adUnitId: ads.config.bannerId,
        size: size,
        request: const AdRequest(nonPersonalizedAds: true),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (!mounted ||
                request != _request ||
                !ads.canRequestAds ||
                generation != ads.generation) {
              unawaited(ad.dispose());
              return;
            }
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, _) {
            unawaited(ad.dispose());
            if (mounted && request == _request) {
              setState(() {
                _banner = null;
                _loaded = false;
              });
            }
          },
        ),
      );
      _banner = banner;
      await banner.load();
    } catch (_) {
      // Missing inventory, no network, or no platform SDK must not affect play.
      if (mounted && request == _request) {
        final failedBanner = _banner;
        setState(() {
          _banner = null;
          _loaded = false;
        });
        await failedBanner?.dispose();
      }
    }
  }

  @override
  void dispose() {
    _request++;
    unawaited(_banner?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ads = ref.watch(adsControllerProvider);
    final billing = ref.watch(playBillingProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([ads, billing]),
      builder: (context, _) {
        if (billing.adFree) return const SizedBox.shrink();
        if (ads.config.isConfigured && ads.audience == null) {
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: OutlinedButton(
                onPressed: () => chooseAdsAudience(context, ref),
                child: const Text('Renseigner ma tranche d’âge'),
              ),
            ),
          );
        }
        if (!ads.canRequestAds) {
          _width = null;
          _request++;
          final oldBanner = _banner;
          _banner = null;
          _loaded = false;
          if (oldBanner != null) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => unawaited(oldBanner.dispose()),
            );
          }
          return const SizedBox.shrink();
        }
        return SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.floor();
              if (width < 320) return const SizedBox.shrink();
              if (_width != width || _consentGeneration != ads.generation) {
                _width = width;
                _consentGeneration = ads.generation;
                final generation = ads.generation;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) unawaited(_load(width, generation));
                });
                return const SizedBox.shrink();
              }
              final banner = _banner;
              if (!_loaded || banner == null) return const SizedBox.shrink();
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Divider(height: 16),
                  Text(
                    'Publicité',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: banner.size.width.toDouble(),
                    height: banner.size.height.toDouble(),
                    child: AdWidget(ad: banner),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
