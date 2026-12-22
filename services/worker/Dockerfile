# STAGE 1: Install production libraries
FROM node:26.13.1-alpine AS deps

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# STAGE 2: Clean runtime image
FROM node:26.13.1-alpine AS runner
RUN apk update && apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm /opt/yarn* \
           /usr/local/bin/npm /usr/local/bin/npx \
           /usr/local/bin/yarn /usr/local/bin/yarnpkg \
           /usr/local/bin/corepack
WORKDIR /app
ENV NODE_ENV=production

COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src

USER node

HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=3 \
  CMD ["node", "src/healthcheck.js"]

CMD ["node", "src/index.js"]
