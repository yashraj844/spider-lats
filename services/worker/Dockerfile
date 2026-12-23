# STAGE 1: Install production libraries
FROM node:26.13.1-alpine AS deps

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# Keep build tools and package managers out of the runtime layers.
FROM node:26.13.1-alpine AS runtime-bin
RUN mkdir -p /runtime/lib && cp /usr/local/bin/node /runtime/node \
 && cp -a /usr/local/lib/. /runtime/lib/ && rm -rf /runtime/lib/node_modules

# Match the Alpine release used by the Node build.
FROM alpine:3.24.4 AS runner
RUN apk upgrade --no-cache && apk add --no-cache libstdc++ libatomic ca-certificates \
 && addgroup -g 1000 node && adduser -D -u 1000 -G node node
COPY --from=runtime-bin /runtime/lib/ /usr/local/lib/
COPY --from=runtime-bin /runtime/node /usr/local/bin/node
RUN set -ex; /usr/local/bin/node --version; \
    /usr/local/bin/node -e 'require("node:assert").strictEqual(process.version, "v26.13.1")'

WORKDIR /app
ENV NODE_ENV=production

COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src

USER node

HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=3 \
  CMD ["node", "src/healthcheck.js"]

CMD ["node", "src/index.js"]
