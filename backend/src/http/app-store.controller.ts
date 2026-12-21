import { Body, Controller, HttpCode, HttpStatus, Post, Res } from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { Response } from 'express';
import { HandleAppStoreNotification, VerifyApplePurchase } from '../domain/usecases/entitlements';
import { AppStoreNotificationDto, VerifyPurchaseDto } from './dto/app-store.dto';
import { presentEntitlement } from './presenters';

@Controller('v1')
export class AppStoreController {
  constructor(
    private readonly verifyPurchase: VerifyApplePurchase,
    private readonly handleNotification: HandleAppStoreNotification,
  ) {}

  /** Appelé par l'appli après un achat, une restauration ou au lancement. */
  @Post('entitlements/apple')
  @HttpCode(HttpStatus.OK)
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  async verify(@Body() body: VerifyPurchaseDto, @Res({ passthrough: true }) res: Response) {
    res.setHeader('Cache-Control', 'no-store');
    return presentEntitlement(await this.verifyPurchase.execute(body.signedTransaction));
  }

  /**
   * URL à déclarer dans App Store Connect (Informations sur l'app → Notifications du serveur App Store, version 2).
   * Répond 200 dès que la notification est prise en compte, y compris en double, pour qu'Apple arrête de la renvoyer.
   */
  @Post('webhooks/app-store')
  @HttpCode(HttpStatus.OK)
  @Throttle({ default: { limit: 600, ttl: 60_000 } })
  async notify(@Body() body: AppStoreNotificationDto) {
    return { outcome: await this.handleNotification.execute(body.signedPayload) };
  }
}
