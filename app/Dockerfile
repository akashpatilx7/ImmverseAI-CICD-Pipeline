# multi-stage to keep the final image small
FROM node:18-alpine AS builder

WORKDIR /app

# copy package files first so npm install layer gets cached
COPY package.json package-lock.json* ./
RUN npm ci --frozen-lockfile

COPY . .


FROM node:18-alpine AS production

LABEL org.opencontainers.image.title="sample-cicd-app"
LABEL org.opencontainers.image.version="1.0.0"
LABEL org.opencontainers.image.source="https://github.com/your-username/cicd-pipeline-demo"

WORKDIR /app

# run as non-root
RUN addgroup -g 1001 -S nodejs && \
    adduser -S nodeapp -u 1001 -G nodejs

COPY --from=builder --chown=nodeapp:nodejs /app/node_modules ./node_modules
COPY --chown=nodeapp:nodejs . .

USER nodeapp

EXPOSE 3000

ENV NODE_ENV=production \
    PORT=3000

HEALTHCHECK --interval=30s --timeout=10s --start-period=15s --retries=3 \
  CMD wget -qO- http://localhost:3000/health || exit 1

CMD ["node", "app.js"]
