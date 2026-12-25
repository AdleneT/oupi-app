/** Erreurs métier. La couche HTTP les traduit en codes de statut ; le domaine ignore HTTP. */
export abstract class DomainError extends Error {
  abstract readonly code: string;
  constructor(message: string) {
    super(message);
    this.name = new.target.name;
  }
}

/** Une donnée viole une règle métier (champ manquant, valeur hors bornes…). */
export class ValidationError extends DomainError {
  readonly code = 'validation_failed';
  constructor(message: string, readonly details: string[] = []) {
    super(message);
  }
}

export class NotFoundError extends DomainError {
  readonly code = 'not_found';
}

/** L'opération heurte l'état actuel (numéro d'épisode déjà pris…). */
export class ConflictError extends DomainError {
  readonly code = 'conflict';
}

/** Contenu réservé aux abonnés, sans droit valide. */
export class EntitlementRequiredError extends DomainError {
  readonly code = 'entitlement_required';
}

/** Preuve d'achat refusée (signature invalide, mauvaise app, mauvais environnement). */
export class InvalidPurchaseError extends DomainError {
  readonly code = 'invalid_purchase';
}

/** L'épisode existe mais sa vidéo n'est pas encore produite. */
export class NotYetAvailableError extends DomainError {
  readonly code = 'not_yet_available';
}

/** Un service extérieur (Apple) ne répond pas : réessayer plus tard. */
export class UpstreamUnavailableError extends DomainError {
  readonly code = 'upstream_unavailable';
}
