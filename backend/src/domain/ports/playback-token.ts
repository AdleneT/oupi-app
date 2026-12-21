export interface PlaybackToken {
  readonly token: string;
  readonly expiresAt: Date;
}

/** Jeton court remis à l'appli après vérification de l'achat, présenté pour lire un épisode abonné. */
export interface PlaybackTokenIssuer {
  issue(originalTransactionId: string, notAfter: Date | null): Promise<PlaybackToken>;
  /** L'originalTransactionId si le jeton est valide et non expiré, sinon null. */
  verify(token: string): Promise<string | null>;
}
