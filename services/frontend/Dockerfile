# STAGE 1: Build the static website files (HTML/CSS/JS)
FROM node:26.13.1-alpine AS builder

WORKDIR /app
COPY package.json build.js ./
COPY src ./src
RUN node build.js

# STAGE 2: Serve those built files using tiny Nginx as non-root
FROM nginx:1.30.8-alpine AS runner
RUN apk update && apk upgrade --no-cache \
 && rm -rf /usr/local/lib/node_modules/npm /opt/yarn* \
           /usr/local/bin/npm /usr/local/bin/npx \
           /usr/local/bin/yarn /usr/local/bin/yarnpkg \
           /usr/local/bin/corepack

# Copy built files from Stage 1 (verify build.js outputs to "dist")
COPY --from=builder /app/dist /usr/share/nginx/html
COPY nginx-frontend.conf /etc/nginx/conf.d/default.conf

# Allow the non-root "nginx" user to write its PID and temp files
RUN sed -i 's|/run/nginx.pid|/tmp/nginx.pid|' /etc/nginx/nginx.conf && \
    sed -i '/user  nginx;/d' /etc/nginx/nginx.conf && \
    chown -R nginx:nginx /var/cache/nginx /var/log/nginx /usr/share/nginx/html

USER nginx
EXPOSE 8080

# L1.2: Verify frontend serves index.html on port 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget -q --spider http://127.0.0.1:8080/ || exit 1

CMD ["nginx", "-g", "daemon off;"]