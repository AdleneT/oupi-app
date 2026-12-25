#!/bin/sh
# Applique les migrations versionnées (jamais `db push`), puis démarre l'API.
# `migrate deploy` est sans effet si la base est à jour, et pose un verrou : plusieurs
# instances qui démarrent ensemble ne migrent pas en parallèle.
set -eu
node node_modules/prisma/build/index.js migrate deploy
exec node dist/main.js
