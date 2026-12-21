import 'dart:math';

import '../entities/episode.dart';
import '../entities/parental_settings.dart';
import '../entities/viewing_history.dart';

/// Pourquoi un épisode ne peut pas démarrer.
enum StartCheck { ok, locked, sleepTime, limitReached }

/// Pourquoi Oupi dort.
enum SleepReason { sleepTime, limitReached }

/// Les règles du GDD qui décident si l'enfant peut regarder. Fonctions pures, sans état.
class ViewingRules {
  const ViewingRules();

  bool isLocked(Episode e, ParentalSettings s) => e.premium && !s.premium;

  int episodesLeft(ParentalSettings s, ViewingHistory h, DateTime now) => max(0, s.dailyLimit - h.startedOn(now));

  /// Un réveil accordé par le parent suspend la limite du jour.
  bool limitReached(ParentalSettings s, ViewingHistory h, DateTime now) => !s.isWokenByParent(now) && episodesLeft(s, h, now) == 0;

  /// Pourquoi Oupi dort, ou `null` s'il est réveillé. L'heure du dodo passe avant la limite du jour.
  SleepReason? sleepReason(ParentalSettings s, ViewingHistory h, DateTime now) {
    if (s.isSleepTime(now)) return SleepReason.sleepTime;
    return limitReached(s, h, now) ? SleepReason.limitReached : null;
  }

  /// Un épisode verrouillé passe toujours par le contrôle parental, jamais par un écran d'achat (GDD §9).
  /// Le verrou passe avant l'heure du dodo, qui passe avant la limite du jour.
  StartCheck checkStart(Episode e, ParentalSettings s, ViewingHistory h, DateTime now) {
    if (isLocked(e, s)) return StartCheck.locked;
    return switch (sleepReason(s, h, now)) {
      SleepReason.sleepTime => StartCheck.sleepTime,
      SleepReason.limitReached => StartCheck.limitReached,
      null => StartCheck.ok,
    };
  }
}
