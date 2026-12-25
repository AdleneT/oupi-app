/** Jetons d'injection : la couche HTTP ne connaît que les cas d'usage, jamais les adaptateurs. */
export const ADAPTERS = Symbol('ADAPTERS');
export const APP_CONFIG = Symbol('APP_CONFIG');
