import 'package:flutter/foundation.dart';

import '../domain/entities/episode.dart';
import '../domain/entities/interactions.dart';
import '../domain/entities/parental_settings.dart';
import '../domain/entities/viewing_history.dart';
import '../domain/ports/catalog_repository.dart';
import '../domain/ports/clock.dart';
import '../domain/ports/history_repository.dart';
import '../domain/ports/settings_repository.dart';
import '../domain/rules/viewing_rules.dart';
import '../domain/usecases/bootstrap_app.dart';
import '../domain/usecases/finish_episode.dart';
import '../domain/usecases/reset_app.dart';
import '../domain/usecases/screen_time_report.dart';
import '../domain/usecases/start_episode.dart';
import '../domain/usecases/update_settings.dart';
import 'serial_queue.dart';
import 'subscription_controller.dart';

export '../domain/rules/viewing_rules.dart' show SleepReason, StartCheck;
export '../domain/usecases/screen_time_report.dart' show DayReport;

/// Façade entre l'interface et le domaine (adaptateur côté « pilote » de l'hexagone).
/// Garde en mémoire l'état courant, appelle les cas d'usage et prévient les widgets.
/// Tout reste sur l'appareil : un seul profil, aucun compte (GDD §12).
class AppState extends ChangeNotifier {
  AppState({
    required this.catalog,
    required this._settings,
    required this._history,
    required Clock clock,
    required this._catalogs,
    required SettingsRepository settingsRepository,
    required HistoryRepository historyRepository,
    ViewingRules rules = const ViewingRules(),
    this.subscriptions,
    this.testPremiumAllowed = false,
  })  : _clock = clock,
        _rules = rules,
        _startEpisode = StartEpisode(history: historyRepository, clock: clock, rules: rules),
        _finishEpisode = FinishEpisode(history: historyRepository),
        _updateSettings = UpdateSettings(settings: settingsRepository),
        _resetApp = ResetApp(settings: settingsRepository, history: historyRepository) {
    subscriptions?.addListener(notifyListeners);
  }

  /// Charge tout puis construit l'état. C'est la racine de composition appelée par `main`.
  static Future<AppState> bootstrap({
    required CatalogRepository catalogs,
    required SettingsRepository settings,
    required HistoryRepository history,
    required Clock clock,
    SubscriptionController? subscriptions,
    bool testPremiumAllowed = false,
  }) async {
    final snapshot = await BootstrapApp(catalogs: catalogs, settings: settings, history: history)();
    return AppState(
      catalog: snapshot.catalog,
      settings: snapshot.settings,
      history: snapshot.history,
      clock: clock,
      catalogs: catalogs,
      settingsRepository: settings,
      historyRepository: history,
      subscriptions: subscriptions,
      testPremiumAllowed: testPremiumAllowed,
    );
  }

  final Catalog catalog;

  /// Les vrais achats intégrés. `null` (tests, plateformes sans boutique) : l'abonnement est simulé
  /// par le réglage `premium`.
  final SubscriptionController? subscriptions;

  /// Builds de test seulement : le bouton « Abo premium test » débloque la version payante sans achat.
  /// Toujours faux dans l'appli publiée, où le réglage `premium` est alors ignoré.
  final bool testPremiumAllowed;
  final Clock _clock;
  final CatalogRepository _catalogs;
  final ViewingRules _rules;
  final StartEpisode _startEpisode;
  final FinishEpisode _finishEpisode;
  final UpdateSettings _updateSettings;
  final ResetApp _resetApp;
  static const _report = ScreenTimeReport();
  final _queue = SerialQueue();

  ParentalSettings _settings;
  ViewingHistory _history;

  ParentalSettings get settings => _settings;
  ViewingHistory get history => _history;
  DateTime get now => _clock.now();

  // Raccourcis de lecture pour les écrans.
  bool get onboardingDone => _settings.onboardingDone;
  int get dailyLimit => _settings.dailyLimit;
  int get sleepHour => _settings.sleepHour;
  bool get premium => (subscriptions?.isActive ?? _settings.premium) || testPremium;

  /// L'accès abonné vient du bouton de test, pas d'un achat.
  bool get testPremium => testPremiumAllowed && _settings.premium && !(subscriptions?.isActive ?? false);

  /// Les réglages tels que les règles doivent les voir : l'abonnement vient de la boutique quand elle existe.
  ParentalSettings get _effective => _settings.copyWith(premium: premium);
  bool get sound => _settings.sound;
  bool get fastPlayback => _settings.fastPlayback;

  bool isSleepTime([DateTime? at]) => _settings.isSleepTime(at ?? now);
  bool isWithinSleepHours(DateTime at) => _settings.isWithinSleepHours(at);

  /// Jusqu'à quand le parent a réveillé Oupi, ou `null` si aucun réveil n'est en cours.
  bool get wokenByParent => _settings.isWokenByParent(now);
  DateTime? get wakeUntil => wokenByParent ? _settings.wakeUntil : null;

  /// Pourquoi Oupi dort, ou `null` s'il est réveillé. Tant qu'il dort, l'enfant n'a accès qu'à l'écran
  /// « Il fait dodo » : seul le code parent ouvre l'espace parents, d'où l'on peut le réveiller.
  SleepReason? get sleepReason => _rules.sleepReason(_effective, _history, now);

  int get startedToday => _history.startedOn(now);
  int get episodesLeftToday => _rules.episodesLeft(_effective, _history, now);
  bool get limitReached => _rules.limitReached(_effective, _history, now);
  bool isLocked(Episode e) => _rules.isLocked(e, _effective);
  bool isWatched(Episode e) => _history.hasWatched(e.id);

  /// Ce qui se passerait si on lançait l'épisode maintenant, sans rien enregistrer.
  StartCheck checkStart(Episode e) => _rules.checkStart(e, _effective, _history, now);

  List<DayReport> lastDays(int days) => _report.lastDays(days, _history, catalog, now);

  Future<EpisodeInteractions> interactionsFor(Episode e) => _catalogs.loadInteractions(e);

  /// Applique les règles et, si l'épisode peut démarrer, compte le lancement.
  /// Passe par la file : la vérification et l'enregistrement se font sur l'état le plus récent.
  Future<StartCheck> startEpisode(Episode e) => _queue.run(() async {
        final outcome = await _startEpisode(e, _effective, _history);
        if (outcome.check == StartCheck.ok) _setHistory(outcome.history);
        return outcome.check;
      });

  Future<void> finishEpisode(Episode e) => _queue.run(() async => _setHistory(await _finishEpisode(e, _history)));

  Future<void> completeOnboarding({required int dailyLimit, required int sleepHour}) =>
      _update((s) => s.copyWith(dailyLimit: dailyLimit, sleepHour: sleepHour, onboardingDone: true));
  Future<void> setDailyLimit(int value) => _update((s) => s.copyWith(dailyLimit: value));
  Future<void> setSleepHour(int hour) => _update((s) => s.copyWith(sleepHour: hour));
  Future<void> setPremium(bool value) => _update((s) => s.copyWith(premium: value));
  Future<void> setSound(bool value) => _update((s) => s.copyWith(sound: value));
  Future<void> setFastPlayback(bool value) => _update((s) => s.copyWith(fastPlayback: value));

  /// Réveille Oupi pour [duration], depuis l'espace parents.
  Future<void> wakeUp(Duration duration) => _update((s) => s.withWakeUntil(now.add(duration)));

  /// Annule le réveil : Oupi suit de nouveau l'heure du dodo et la limite du jour.
  Future<void> sendBackToSleep() => _update((s) => s.withWakeUntil(null));

  Future<void> resetAll() => _queue.run(() async {
        final (s, h) = await _resetApp();
        _settings = s;
        _history = h;
        notifyListeners();
      });

  /// Le changement est calculé à partir des réglages au moment où il s'exécute, pas au moment de l'appel :
  /// deux réglages changés coup sur coup se cumulent au lieu de s'écraser.
  /// L'état n'est modifié qu'une fois l'écriture réussie.
  Future<void> _update(ParentalSettings Function(ParentalSettings current) change) => _queue.run(() async {
        final next = change(_settings);
        if (next == _settings) return;
        _settings = await _updateSettings(next);
        notifyListeners();
      });

  @override
  void dispose() {
    subscriptions?.removeListener(notifyListeners);
    super.dispose();
  }

  void _setHistory(ViewingHistory next) {
    if (identical(next, _history)) return;
    _history = next;
    notifyListeners();
  }
}
