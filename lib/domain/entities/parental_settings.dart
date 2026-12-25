/// Réglages choisis par le parent (GDD §10). Objet-valeur immuable.
class ParentalSettings {
  const ParentalSettings({
    this.onboardingDone = false,
    int dailyLimit = defaultDailyLimit,
    int sleepHour = defaultSleepHour,
    this.premium = false,
    this.sound = true,
    this.fastPlayback = false,
    this.wakeUntil,
  })  : dailyLimit = dailyLimit < minDailyLimit
            ? minDailyLimit
            : dailyLimit > maxDailyLimit
                ? maxDailyLimit
                : dailyLimit,
        // Invariant : l'heure du dodo reste entre 17 h et 21 h, même si le stockage est corrompu.
        // Sans ce garde-fou, une valeur comme 3 ferait dormir l'appli de 3 h à 7 h... puis toute la journée.
        sleepHour = sleepHour < minSleepHour
            ? minSleepHour
            : sleepHour > maxSleepHour
                ? maxSleepHour
                : sleepHour;

  static const minDailyLimit = 1;
  static const maxDailyLimit = 3;
  static const defaultDailyLimit = 1;
  static const defaultSleepHour = 19;
  static const minSleepHour = 17;
  static const maxSleepHour = 21;
  static const sleepHourChoices = [17, 18, 19, 20, 21];

  /// Heure du réveil : l'appli dort entre l'heure du dodo et 7 h.
  static const wakeHour = 7;

  /// Durées proposées au parent pour réveiller Oupi malgré le mode dodo.
  static const wakeDurations = [Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2)];

  static const defaults = ParentalSettings();

  final bool onboardingDone;

  /// Épisodes par jour, toujours entre [minDailyLimit] et [maxDailyLimit].
  final int dailyLimit;
  final int sleepHour;

  /// Prototype : simule l'abonnement. Les vrais achats intégrés viendront avec `in_app_purchase`.
  final bool premium;
  final bool sound;

  /// Mode test du prototype : la maquette d'épisode défile dix fois plus vite.
  final bool fastPlayback;

  /// Le parent a réveillé Oupi : l'heure du dodo et la limite du jour sont suspendues jusqu'à cet instant.
  final DateTime? wakeUntil;

  bool isWokenByParent(DateTime at) => wakeUntil != null && at.isBefore(wakeUntil!);

  /// L'heure est-elle dans la plage du dodo, sans tenir compte d'un réveil par le parent ?
  bool isWithinSleepHours(DateTime at) => at.hour >= sleepHour || at.hour < wakeHour;

  /// L'appli dort de l'heure du dodo jusqu'à [wakeHour], sauf si le parent l'a réveillée.
  bool isSleepTime(DateTime at) => !isWokenByParent(at) && isWithinSleepHours(at);

  /// Réveille Oupi jusqu'à [until] ; `null` annule le réveil.
  ParentalSettings withWakeUntil(DateTime? until) => ParentalSettings(
        onboardingDone: onboardingDone,
        dailyLimit: dailyLimit,
        sleepHour: sleepHour,
        premium: premium,
        sound: sound,
        fastPlayback: fastPlayback,
        wakeUntil: until,
      );

  ParentalSettings copyWith({
    bool? onboardingDone,
    int? dailyLimit,
    int? sleepHour,
    bool? premium,
    bool? sound,
    bool? fastPlayback,
  }) =>
      ParentalSettings(
        onboardingDone: onboardingDone ?? this.onboardingDone,
        dailyLimit: dailyLimit ?? this.dailyLimit,
        sleepHour: sleepHour ?? this.sleepHour,
        premium: premium ?? this.premium,
        sound: sound ?? this.sound,
        fastPlayback: fastPlayback ?? this.fastPlayback,
        wakeUntil: wakeUntil,
      );

  @override
  bool operator ==(Object other) =>
      other is ParentalSettings &&
      other.onboardingDone == onboardingDone &&
      other.dailyLimit == dailyLimit &&
      other.sleepHour == sleepHour &&
      other.premium == premium &&
      other.sound == sound &&
      other.fastPlayback == fastPlayback &&
      other.wakeUntil == wakeUntil;

  @override
  int get hashCode => Object.hash(onboardingDone, dailyLimit, sleepHour, premium, sound, fastPlayback, wakeUntil);
}
