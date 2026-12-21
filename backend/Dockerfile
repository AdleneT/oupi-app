# syntax=docker/dockerfile:1.6
# Image de production : build TypeScript + client Prisma, puis image minimale sans dépendances de dev.

FROM node:22-bookworm-slim AS builder
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates curl \
  && rm -rf /var/lib/apt/lists/*
COPY package.json package-lock.json ./
COPY prisma ./prisma
RUN npm ci --no-audit --no-fund
COPY tsconfig.json tsconfig.build.json ./
COPY src ./src
COPY scripts ./scripts
RUN npx prisma generate && npm run build
# Certificats racine Apple, récupérés à la construction depuis apple.com.
RUN APPLE_ROOT_CA_DIR=/app/certs node scripts/fetch-apple-root-cas.js
RUN npm prune --omit=dev

FROM node:22-bookworm-slim AS runtime
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates curl tini \
  && rm -rf /var/lib/apt/lists/* \
  && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin oupi
ENV NODE_ENV=production PORT=3000 APPLE_ROOT_CA_DIR=/app/certs
COPY --from=builder --chown=oupi:oupi /app/node_modules ./node_modules
COPY --from=builder --chown=oupi:oupi /app/dist ./dist
COPY --from=builder --chown=oupi:oupi /app/prisma ./prisma
COPY --from=builder --chown=oupi:oupi /app/certs ./certs
COPY --from=builder --chown=oupi:oupi /app/package.json ./package.json
COPY --chown=oupi:oupi docker-entrypoint.sh ./docker-entrypoint.sh
RUN chmod 0555 /app/docker-entrypoint.sh
USER oupi
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${PORT}/health" || exit 1
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/app/docker-entrypoint.sh"]
