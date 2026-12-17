# STAGE 1: Install production libraries
FROM node:26.13.1-alpine AS deps
RUN apk update && apk upgrade --no-cache
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# STAGE 2: Clean runtime image
FROM node:26.13.1-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production

COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src

USER node

# L1.2: Worker has no web port, so verify the Node worker process is alive
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD pgrep -f "node src/index.js" > /dev/null || exit 1

CMD ["node", "src/index.js"]