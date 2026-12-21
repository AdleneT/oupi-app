import { IsString, Matches, MaxLength } from 'class-validator';

const JWS = /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;

export class VerifyPurchaseDto {
  /** `Transaction.jwsRepresentation` de StoreKit 2. */
  @IsString() @MaxLength(20_000) @Matches(JWS, { message: 'signedTransaction : JWS attendu' })
  signedTransaction!: string;
}

/** Corps envoyé par Apple (App Store Server Notifications v2). */
export class AppStoreNotificationDto {
  @IsString() @MaxLength(60_000) @Matches(JWS, { message: 'signedPayload : JWS attendu' })
  signedPayload!: string;
}
