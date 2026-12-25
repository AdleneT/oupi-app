import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  IsArray,
  IsBoolean,
  IsIn,
  IsInt,
  IsNumber,
  IsOptional,
  IsString,
  IsUrl,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
  ValidateIf,
  ValidateNested,
} from 'class-validator';
import { EPISODE_FAMILIES, EpisodeAccess, EpisodeFamily, MAX_EPISODE_SECONDS } from '../../domain/entities/episode';
import { PauseOutcome } from '../../domain/entities/interactions';

/** Contrôle de forme à l'entrée de l'API. Les règles métier restent dans le domaine. */
export class ActivitySheetDto {
  @IsString() @MinLength(1) @MaxLength(160) title!: string;
  @IsOptional() @IsString() @MaxLength(60) duration?: string;
  @IsArray() @ArrayMaxSize(30) @IsString({ each: true }) @MaxLength(200, { each: true }) materials: string[] = [];
  @IsArray() @ArrayMaxSize(30) @IsString({ each: true }) @MaxLength(400, { each: true }) steps: string[] = [];
  @IsOptional() @IsString() @MaxLength(300) question?: string;
}

export class SaveEpisodeDto {
  @IsInt() @Min(1) @Max(999) number!: number;
  @IsIn(EPISODE_FAMILIES) family!: EpisodeFamily;
  @IsString() @MinLength(1) @MaxLength(120) theme!: string;
  @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(120) title: string | null = null;
  @IsString() @MinLength(1) @MaxLength(240) notion!: string;
  @IsString() @MinLength(1) @MaxLength(2000) pitch!: string;
  @ValidateNested() @Type(() => ActivitySheetDto) activity!: ActivitySheetDto;
  @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(120) song: string | null = null;
  @ValidateIf((_, v) => v !== null) @IsInt() songSeconds: number | null = null;
  @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(2048) songAudio: string | null = null;
  @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(2048) songCover: string | null = null;
  @IsIn(['free', 'premium']) access!: EpisodeAccess;
  @IsInt() @Min(1) @Max(MAX_EPISODE_SECONDS) durationSeconds!: number;
  @ValidateIf((_, v) => v !== null)
  @IsUrl({ protocols: ['https'], require_protocol: true })
  @MaxLength(2048)
  videoUrl: string | null = null;
}

export class TouchZoneDto {
  @IsString() @Matches(/^[a-z0-9-]{1,40}$/) id!: string;
  @IsNumber() x!: number;
  @IsNumber() y!: number;
  @IsNumber() w!: number;
  @IsNumber() h!: number;
  @IsBoolean() correct!: boolean;
  @IsOptional() @IsString() @MaxLength(16) symbol?: string;
}

const OUTCOMES: PauseOutcome[] = ['resume', 'wiggle'];

export class TouchPauseDto {
  @IsString() @Matches(/^[a-z0-9-]{1,40}$/) id!: string;
  @IsNumber() atSeconds!: number;
  @IsNumber() timeoutSeconds!: number;
  @IsArray() @ArrayMaxSize(8) @ValidateNested({ each: true }) @Type(() => TouchZoneDto) zones!: TouchZoneDto[];
  @IsIn(OUTCOMES) onWrong!: PauseOutcome;
  @IsIn(OUTCOMES) onCorrect!: PauseOutcome;
  @IsIn(OUTCOMES) onTimeout!: PauseOutcome;
}

export class SaveInteractionsDto {
  @IsArray() @ArrayMaxSize(20) @ValidateNested({ each: true }) @Type(() => TouchPauseDto) touchPauses!: TouchPauseDto[];
}
