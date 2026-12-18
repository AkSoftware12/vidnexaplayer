import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:videoplayer/Billing/billing_service.dart';
import 'package:videoplayer/Billing/premium_table_strings.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Fixtures built from the same wrapper types Play Billing hands the plugin.
// ─────────────────────────────────────────────────────────────────────────────

PricingPhaseWrapper _phase(String formatted, int micros) => PricingPhaseWrapper(
      billingCycleCount: 0,
      billingPeriod: 'P1Y',
      formattedPrice: formatted,
      priceAmountMicros: micros,
      priceCurrencyCode: 'INR',
      recurrenceMode: RecurrenceMode.infiniteRecurring,
    );

SubscriptionOfferDetailsWrapper _offer(
  String basePlanId,
  String formatted,
  int micros, {
  String? offerId,
}) =>
    SubscriptionOfferDetailsWrapper(
      basePlanId: basePlanId,
      offerId: offerId,
      offerTags: const <String>[],
      offerIdToken: 'token-$basePlanId-${offerId ?? 'base'}',
      pricingPhases: <PricingPhaseWrapper>[_phase(formatted, micros)],
    );

/// One `premium` subscription carrying [offers], flattened by the plugin into
/// one [GooglePlayProductDetails] per offer, exactly as Play returns it.
List<GooglePlayProductDetails> _premium(
  List<SubscriptionOfferDetailsWrapper> offers,
) =>
    GooglePlayProductDetails.fromProductDetails(
      ProductDetailsWrapper(
        description: 'Premium',
        name: 'Premium',
        productId: BillingService.kSubscriptionId,
        productType: ProductType.subs,
        title: 'Premium',
        subscriptionOfferDetails: offers,
      ),
    );

List<GooglePlayProductDetails> _lifetime() =>
    GooglePlayProductDetails.fromProductDetails(
      const ProductDetailsWrapper(
        description: 'Lifetime',
        name: 'Lifetime',
        productId: BillingService.kLifetimeId,
        productType: ProductType.inapp,
        title: 'Lifetime',
        oneTimePurchaseOfferDetails: OneTimePurchaseOfferDetailsWrapper(
          formattedPrice: '₹499.00',
          priceAmountMicros: 499000000,
          priceCurrencyCode: 'INR',
        ),
      ),
    );

GooglePlayPurchaseDetails _purchase(
  String productId, {
  PurchaseStateWrapper state = PurchaseStateWrapper.purchased,
  int purchaseTime = 1700000000000,
  bool autoRenewing = true,
  bool acknowledged = true,
}) {
  final details = GooglePlayPurchaseDetails.fromPurchase(
    PurchaseWrapper(
      orderId: 'GPA.$productId',
      packageName: 'com.vidnexa.videoplayer',
      purchaseTime: purchaseTime,
      purchaseToken: 'token-$productId',
      signature: 'sig',
      products: <String>[productId],
      isAutoRenewing: autoRenewing,
      originalJson: '{}',
      isAcknowledged: acknowledged,
      purchaseState: state,
    ),
  ).single;
  // Set the same way the plugin's queryPastPurchases does.
  details.pendingCompletePurchase = !acknowledged;
  return details;
}

void main() {
  group('basePlanOffers', () {
    test('picks the yearly base plan, not the monthly one', () {
      final all = _premium(<SubscriptionOfferDetailsWrapper>[
        _offer('monthly', '₹29.00', 29000000),
        _offer('yearly', '₹199.00', 199000000),
      ]);

      final yearly = BillingService.basePlanOffers(all, 'yearly');
      final monthly = BillingService.basePlanOffers(all, 'monthly');

      expect(yearly.plain?.price, '₹199.00');
      expect(yearly.promo, isNull);
      expect(monthly.plain?.price, '₹29.00');
    });

    test('separates a discount offer from the standing price', () {
      final all = _premium(<SubscriptionOfferDetailsWrapper>[
        _offer('yearly', '₹149.00', 149000000, offerId: 'launch'),
        _offer('yearly', '₹199.00', 199000000),
      ]);

      final yearly = BillingService.basePlanOffers(all, 'yearly');

      expect(yearly.plain?.price, '₹199.00');
      expect(yearly.promo?.price, '₹149.00');
    });

    test('returns nothing for a base plan Play does not have', () {
      final all = <GooglePlayProductDetails>[
        ..._premium(<SubscriptionOfferDetailsWrapper>[
          _offer('yearly', '₹199.00', 199000000),
        ]),
        ..._lifetime(),
      ];

      final monthly = BillingService.basePlanOffers(all, 'monthly');

      expect(monthly.plain, isNull);
      expect(monthly.promo, isNull);
    });
  });

  group('discountPercent', () {
    final offers = BillingService.basePlanOffers(
      _premium(<SubscriptionOfferDetailsWrapper>[
        _offer('yearly', '₹149.00', 149000000, offerId: 'launch'),
        _offer('yearly', '₹199.00', 199000000),
      ]),
      'yearly',
    );

    test('is computed from the real Play prices', () {
      expect(BillingService.discountPercent(offers.plain, offers.promo), 25);
    });

    test('is null when there is no discount offer', () {
      expect(BillingService.discountPercent(null, offers.plain), isNull);
    });

    test('is null when the "offer" is not cheaper', () {
      expect(BillingService.discountPercent(offers.promo, offers.plain),
          isNull);
    });
  });

  group('summarizePurchases', () {
    test('owns nothing when Play returns nothing', () {
      final s = BillingService.summarizePurchases(<GooglePlayPurchaseDetails>[]);

      expect(s.entitled, isFalse);
      expect(s.pending, isFalse);
      expect(s.ownsLifetime, isFalse);
      expect(s.subscriptionPurchasedAt, isNull);
      expect(s.toComplete, isEmpty);
    });

    test('an active subscription grants premium with its purchase date', () {
      final s = BillingService.summarizePurchases(<GooglePlayPurchaseDetails>[
        _purchase(BillingService.kSubscriptionId,
            purchaseTime: 1700000000000, autoRenewing: false),
      ]);

      expect(s.entitled, isTrue);
      expect(s.ownsLifetime, isFalse);
      expect(s.subscriptionPurchasedAt,
          DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(s.subscriptionAutoRenewing, isFalse);
    });

    test('lifetime alone grants premium, with no subscription date', () {
      final s = BillingService.summarizePurchases(<GooglePlayPurchaseDetails>[
        _purchase(BillingService.kLifetimeId),
      ]);

      expect(s.entitled, isTrue);
      expect(s.ownsLifetime, isTrue);
      expect(s.subscriptionPurchasedAt, isNull);
    });

    test('a pending (UPI) payment is not ownership', () {
      final s = BillingService.summarizePurchases(<GooglePlayPurchaseDetails>[
        _purchase(BillingService.kSubscriptionId,
            state: PurchaseStateWrapper.pending, acknowledged: false),
      ]);

      expect(s.entitled, isFalse);
      expect(s.pending, isTrue);
      // Acknowledging an unsettled purchase is invalid.
      expect(s.toComplete, isEmpty);
    });

    test('unacknowledged owned purchases are queued for acknowledgement', () {
      final unacked = _purchase(BillingService.kLifetimeId, acknowledged: false);
      final s = BillingService.summarizePurchases(<GooglePlayPurchaseDetails>[
        unacked,
        _purchase(BillingService.kSubscriptionId),
      ]);

      expect(s.entitled, isTrue);
      expect(s.toComplete, <GooglePlayPurchaseDetails>[unacked]);
    });

    test('products this app does not sell are ignored', () {
      final s = BillingService.summarizePurchases(<GooglePlayPurchaseDetails>[
        _purchase('some_other_sku', acknowledged: false),
      ]);

      expect(s.entitled, isFalse);
      expect(s.toComplete, isEmpty);
    });
  });

  group('billing period and the yearly "cheapest" badge', () {
    SubscriptionOfferDetailsWrapper offerWith(
      String basePlanId,
      int micros,
      String period,
    ) =>
        SubscriptionOfferDetailsWrapper(
          basePlanId: basePlanId,
          offerId: null,
          offerTags: const <String>[],
          offerIdToken: 'token-$basePlanId',
          pricingPhases: <PricingPhaseWrapper>[
            PricingPhaseWrapper(
              billingCycleCount: 0,
              billingPeriod: period,
              formattedPrice: '₹${micros ~/ 1000000}.00',
              priceAmountMicros: micros,
              priceCurrencyCode: 'INR',
              recurrenceMode: RecurrenceMode.infiniteRecurring,
            ),
          ],
        );

    final all = _premium(<SubscriptionOfferDetailsWrapper>[
      offerWith('monthly', 29000000, 'P1M'),
      offerWith('yearly', 199000000, 'P1Y'),
    ]);
    final yearly = BillingService.basePlanOffers(all, 'yearly').plain;
    final monthly = BillingService.basePlanOffers(all, 'monthly').plain;
    final lifetime = _lifetime().single;

    test('the period is the one Play reports', () {
      expect(BillingService.billingPeriodOf(yearly), 'P1Y');
      expect(BillingService.billingPeriodOf(monthly), 'P1M');
      expect(BillingService.billingPeriodOf(lifetime), isNull);
      expect(BillingService.monthsIn('P1Y'), 12);
      expect(BillingService.monthsIn('P3M'), 3);
      expect(BillingService.monthsIn('P1W'), isNull);
      expect(BillingService.parsePeriod('junk'), isNull);
    });

    test('yearly is "cheapest" only when Play\'s prices say so', () {
      // ₹199/12 ≈ ₹16.6 a month < ₹29, and ₹199 < ₹499 lifetime.
      expect(
        BillingService.isYearlyCheapest(
            yearly: yearly, monthly: monthly, lifetime: lifetime),
        isTrue,
      );

      final pricey = BillingService.basePlanOffers(
        _premium(<SubscriptionOfferDetailsWrapper>[
          offerWith('yearly', 499000000, 'P1Y'),
        ]),
        'yearly',
      ).plain;
      // ₹499/12 ≈ ₹41.6 a month is not below ₹29.
      expect(BillingService.isYearlyCheapest(yearly: pricey, monthly: monthly),
          isFalse);
      // Not below lifetime up front either.
      expect(BillingService.isYearlyCheapest(yearly: pricey, lifetime: lifetime),
          isFalse);
      expect(BillingService.isYearlyCheapest(yearly: null), isFalse);
    });
  });

  test('every Free vs Premium string has Hindi', () {
    for (final key in PremiumTableStrings.keys) {
      expect(PremiumTableStrings.hasHindi(key), isTrue, reason: key);
    }
  });
}
