import { BadRequestException, PipeTransform } from '@nestjs/common';

export class EpisodeIdPipe implements PipeTransform<string, string> {
  transform(value: string): string {
    if (!/^ep\d{2,3}$/.test(value)) throw new BadRequestException('Identifiant d’épisode attendu, ex. ep04');
    return value;
  }
}
