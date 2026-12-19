# Build using the same Node version/architecture for native modules and runtime.
FROM node:24.24.0-trixie-slim AS build
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends python3 make g++ \
    && rm -rf /var/lib/apt/lists/* \
    && npm install --global @yarnpkg/cli-dist@4.13.0
COPY . .
# Validate the exact dependency graph before building the shared frontend/backend bundle.
RUN yarn install --immutable && yarn build:backend

FROM node:24.24.0-trixie-slim AS runtime-deps
ENV NODE_ENV=production
RUN apt-get update && apt-get install -y --no-install-recommends python3 make g++ \
    && rm -rf /var/lib/apt/lists/* \
    && npm install --global @yarnpkg/cli-dist@4.13.0 \
    && install -d -o node -g node /app /var/lib/backstage
WORKDIR /app
USER 1000:1000
COPY --from=build --chown=node:node /app/yarn.lock /app/package.json /app/.yarnrc.yml /app/backstage.json ./
COPY --from=build --chown=node:node /app/packages/backend/dist/skeleton.tar.gz ./
RUN tar -xzf skeleton.tar.gz && rm skeleton.tar.gz \
    && yarn workspaces focus --all --production && yarn cache clean --all
COPY --from=build --chown=node:node /app/packages/backend/dist/bundle.tar.gz ./
RUN tar -xzf bundle.tar.gz && rm bundle.tar.gz

FROM node:24.24.0-trixie-slim AS runtime
ENV NODE_ENV=production
WORKDIR /app
RUN install -d -o node -g node /var/lib/backstage
COPY --from=runtime-deps --chown=node:node /app/ /app/
USER 1000:1000
COPY --chown=node:node app-config.production.yaml ./
COPY --chown=node:node examples/ ./examples/
COPY --chown=node:node scripts/start-production.cjs ./scripts/
EXPOSE 7007
ENTRYPOINT ["node", "scripts/start-production.cjs"]
