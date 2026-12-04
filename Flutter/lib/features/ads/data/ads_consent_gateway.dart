import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';

abstract class AdsConsentGateway {
  Future<void> updateConsent();
  Future<void> showConsentIfRequired();
  Future<bool> canRequestAds();
  Future<bool> privacyOptionsRequired();
  Future<void> showPrivacyOptions();
  Future<void> initializeAds();
}

class GoogleAdsConsentGateway implements AdsConsentGateway {
  @override
  Future<void> updateConsent() {
    final result = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(tagForUnderAgeOfConsent: false),
      () => result.complete(),
      (error) => result.completeError(StateError(error.message)),
    );
    return result.future;
  }

  @override
  Future<void> showConsentIfRequired() async {
    await ConsentForm.loadAndShowConsentFormIfRequired((error) {
      if (error != null) throw StateError(error.message);
    });
  }

  @override
  Future<bool> canRequestAds() => ConsentInformation.instance.canRequestAds();

  @override
  Future<bool> privacyOptionsRequired() async =>
      await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
      PrivacyOptionsRequirementStatus.required;

  @override
  Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((error) {
      if (error != null) throw StateError(error.message);
    });
  }

  @override
  Future<void> initializeAds() async {
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(
        maxAdContentRating: MaxAdContentRating.pg,
        // The age screen permits ads only from 16. Keep teen protections for
        // every eligible player, including adults, without collecting a DOB.
        ageRestrictedTreatment: AgeRestrictedTreatment.teen,
      ),
    );
    await MobileAds.instance.initialize();
  }
}
