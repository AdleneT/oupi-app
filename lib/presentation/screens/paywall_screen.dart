import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../application/app_scope.dart';
import '../../application/subscription_controller.dart';
import '../../domain/entities/subscription.dart';
import 'package:url_launcher/url_launcher.dart';
import '../responsive.dart';
import '../theme.dart';

/// Abonnement, côté parent uniquement (on y arrive toujours après le contrôle parental).
/// Décision du 4 nov. 2026 : abonnement dès le lancement, 2,99 €/mois ou 19,99 €/an, essai de 7 jours.
///
/// Sur iPhone et iPad, l'achat passe par l'App Store (StoreKit 2) et, si l'appli a un serveur, par sa
/// vérification. Sans boutique (tests, autres plateformes), l'abonnement est simulé en debug seulement.
class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key});

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

/// Le prix d'une formule tel que l'App Store le donne. Sans boutique (debug, autres plateformes),
/// le prix décidé ; boutique muette : un tiret plutôt qu'un prix inventé.
String planPrice(SubscriptionController? subs, PlanPeriod period) {
  if (subs == null) return period == PlanPeriod.monthly ? '2,99 €' : '19,99 €';
  return subs.product(period)?.displayPrice ?? '—';
}

/// Conditions d'utilisation : le contrat de licence standard d'Apple, sauf si un contrat propre à Oupi
/// est déclaré dans App Store Connect.
const termsOfUseUrl = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';

/// Politique de confidentialité, fixée à la compilation : `--dart-define=OUPI_PRIVACY_URL=https://…`.
/// Obligatoire pour publier (catégorie Enfants et abonnements).
const privacyPolicyUrl = String.fromEnvironment('OUPI_PRIVACY_URL');

Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Message affiché au parent après une action sur l'abonnement.
String subscriptionMessage(SubscriptionNotice notice) => switch (notice) {
      SubscriptionNotice.purchased => 'Merci ! Tous les épisodes sont débloqués.',
      SubscriptionNotice.restored => 'Abonnement retrouvé : tous les épisodes sont débloqués.',
      SubscriptionNotice.nothingToRestore => 'Aucun abonnement en cours sur ce compte Apple.',
      SubscriptionNotice.pending => 'Achat en attente d’approbation. Oupi se débloquera dès qu’il sera accepté.',
      SubscriptionNotice.canceled => 'Achat annulé.',
      SubscriptionNotice.failed => 'L’achat n’a pas abouti. Vous n’avez pas été débité. Réessayez plus tard.',
      SubscriptionNotice.storeUnavailable => 'L’App Store ne répond pas. Vérifiez la connexion puis réessayez.',
    };

class _PaywallScreenState extends State<PaywallScreen> {
  bool _yearly = true;
  StreamSubscription<SubscriptionNotice>? _notices;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _notices ??= AppScope.read(context).subscriptions?.notices.listen(_onNotice);
  }

  void _onNotice(SubscriptionNotice notice) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(subscriptionMessage(notice))));
    if (notice == SubscriptionNotice.purchased || notice == SubscriptionNotice.restored) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _notices?.cancel();
    super.dispose();
  }

  Future<void> _simulate() async {
    final state = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await state.setPremium(true);
    messenger.showSnackBar(const SnackBar(content: Text('Abonnement simulé : tous les épisodes sont débloqués.')));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final subs = state.subscriptions;
    final l = context.layout;
    final busy = subs?.busy ?? false;
    final period = _yearly ? PlanPeriod.yearly : PlanPeriod.monthly;
    final VoidCallback? subscribe = state.premium || busy
        ? null
        : subs != null
            // Pas de prix de l'App Store, pas d'achat : on n'affiche jamais un prix inventé.
            ? (subs.product(period) == null ? null : () => subs.buy(period))
            : kDebugMode
                ? _simulate
                : null;

    final benefits = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in const [
          'Les 10 épisodes, puis les nouveaux dès leur sortie',
          'Toutes les chansons dans le juke-box, à tout moment',
          'Toutes les fiches activités à faire ensemble',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.check_circle_rounded, color: OupiColors.leaf, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(line, style: body(16))),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'Le contrôle du temps d’écran reste gratuit, et il n’y a jamais de publicité.',
          style: body(14, color: OupiColors.muted),
        ),
      ],
    );

    final plans = Column(
      children: [
        _Plan(
          selected: !_yearly,
          title: 'Mensuel',
          price: '${planPrice(subs, PlanPeriod.monthly)} / mois',
          onTap: () => setState(() => _yearly = false),
        ),
        const SizedBox(height: 10),
        _Plan(
          selected: _yearly,
          title: 'Annuel',
          price: '${planPrice(subs, PlanPeriod.yearly)} / an',
          note: 'Le plus avantageux',
          onTap: () => setState(() => _yearly = true),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: subscribe,
            child: busy
                ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 3))
                : Text(state.premium ? 'Vous êtes abonné' : 'S’abonner'),
          ),
        ),
        if (state.testPremiumAllowed && (state.testPremium || !state.premium)) ...[
          const SizedBox(height: 10),
          const SizedBox(width: double.infinity, child: TestPremiumButton()),
        ],
        const SizedBox(height: 8),
        if (subs != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: busy ? null : subs.restore, child: const Text('Restaurer un achat')),
          ),
        if (subs == null)
          Text(
            kDebugMode ? 'Debug : l’abonnement est simulé, aucun paiement.' : 'L’abonnement arrive bientôt sur cet appareil.',
            style: body(13, weight: 700, color: OupiColors.muted),
          )
        else
          // Mentions demandées par Apple pour un abonnement à renouvellement automatique.
          Text(
            '7 jours gratuits pour un premier abonnement, puis le prix choisi, débité sur votre compte Apple. '
            'L’abonnement se renouvelle automatiquement sauf résiliation au moins 24 heures avant la fin de la période. '
            'Vous pouvez le gérer ou le résilier dans les réglages de votre compte App Store.',
            style: body(12.5, color: OupiColors.muted),
          ),
        // Liens obligatoires pour un abonnement. L'écran est derrière le contrôle parental.
        Wrap(
          spacing: 4,
          children: [
            TextButton(onPressed: () => _open(termsOfUseUrl), child: const Text('Conditions d’utilisation')),
            if (privacyPolicyUrl.isNotEmpty)
              TextButton(onPressed: () => _open(privacyPolicyUrl), child: const Text('Politique de confidentialité')),
          ],
        ),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: CenteredScroll(
          padding: EdgeInsets.fromLTRB(l.gutter * 1.5, l.gutter * 0.5, l.gutter * 1.5, l.gutter),
          maxWidth: 1000,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Fermer',
              ),
              Text('ABONNEMENT', style: body(13, weight: 800, color: OupiColors.apricotInk)),
              const SizedBox(height: 6),
              Text(
                state.premium ? 'Vous êtes abonné.' : 'Tous les épisodes d’Oupi, sans publicité.',
                style: display(l.isCompact ? 26 : 30),
              ),
              const SizedBox(height: 16),
              // Deux colonnes quand il y a la place, sinon les avantages puis les formules.
              if (l.isNarrow)
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 20, children: [benefits, plans])
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 24,
                  children: [
                    Expanded(child: benefits),
                    Expanded(child: plans),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// « Abo premium test » : active ou coupe la version payante sans achat, dans les builds de test seulement.
class TestPremiumButton extends StatelessWidget {
  const TestPremiumButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final active = state.testPremium;
    return OutlinedButton.icon(
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        await state.setPremium(!active);
        messenger.showSnackBar(
          SnackBar(
            content: Text(active ? 'Abo test arrêté : retour à la version gratuite.' : 'Abo test activé : tout est débloqué, sans paiement.'),
          ),
        );
      },
      icon: const Icon(Icons.science_rounded),
      label: Text(active ? 'Arrêter l’abo test' : 'Abo premium test'),
    );
  }
}

class _Plan extends StatelessWidget {
  const _Plan({required this.selected, required this.title, required this.price, required this.onTap, this.note});
  final bool selected;
  final String title;
  final String price;
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? OupiColors.apricotSoft : Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: selected ? OupiColors.apricot : OupiColors.line, width: 2),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: LayoutBuilder(
          builder: (context, c) {
            // Carte étroite : le prix passe sous le titre au lieu de déborder à droite.
            final stacked = c.maxWidth < 300;
            final priceText = Text(price, style: display(20), maxLines: 1, overflow: TextOverflow.ellipsis);
            return Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: selected ? OupiColors.apricotInk : OupiColors.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: body(16, weight: 800)),
                      if (note != null) Text(note!, style: body(13, weight: 700, color: OupiColors.sageInk)),
                      if (stacked) priceText,
                    ],
                  ),
                ),
                if (!stacked) ...[const SizedBox(width: 8), Flexible(child: priceText)],
              ],
            );
          },
        ),
      ),
    ),
  );
}
