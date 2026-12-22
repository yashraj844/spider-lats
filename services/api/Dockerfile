# STAGE 1: Install only production libraries
FROM node:26.13.1-alpine AS deps

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# STAGE 2: Tiny final image that actually runs the API
FROM node:26.13.1-alpine AS runner
RUN apk update && apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm /opt/yarn* \
           /usr/local/bin/npm /usr/local/bin/npx \
           /usr/local/bin/yarn /usr/local/bin/yarnpkg \
           /usr/local/bin/corepack

WORKDIR /app
ENV NODE_ENV=production

# L1.8: Build-time info passed in during "docker build"
ARG GIT_SHA=dev
ARG BUILD_TIME=unknown
ARG GITHUB_USER=unknown
ENV GIT_SHA=$GIT_SHA \
    BUILD_TIME=$BUILD_TIME \
    GITHUB_USER=$GITHUB_USER

# Copy only what the API needs to run, owned by non-root user "node"
COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src
COPY --chown=node:node migrations ./migrations

# Switch from root to built-in non-root user
USER node
EXPOSE 3000

HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=3 \
  CMD ["node", "src/healthcheck.js"]

CMD ["node", "src/index.js"]
