# Install the application Crystal dependencies
FROM crystallang/crystal:1.22.3-alpine AS crystal_dependencies
ENV LUCKY_ENV=production
ENV SKIP_LUCKY_TASK_PRECOMPILATION=1
WORKDIR /shards
COPY shard.yml shard.lock* ./
RUN shards install --without-development

# Install the application Yarn dependencies, then compile production CSS/JS
FROM node:alpine AS asset_build
RUN npm install -g yarn
WORKDIR /assets
COPY . .
RUN yarn install
RUN yarn prod

# Build the Lucky tasks binary
FROM crystallang/crystal:1.22.3-alpine AS lucky_tasks_build
ENV LUCKY_ENV=production
RUN apk --no-cache add yaml-static
COPY . .
COPY --from=crystal_dependencies /shards/lib lib
COPY --from=asset_build /assets/public public
RUN crystal build --static --release tasks.cr -o /usr/local/bin/lucky

# Build the webserver binary
FROM crystallang/crystal:1.22.3-alpine AS lucky_webserver_build
WORKDIR /webserver_build
RUN apk --no-cache add yaml-static
ENV LUCKY_ENV=production
COPY . .
COPY --from=crystal_dependencies /shards/shard.lock shard.lock
COPY --from=crystal_dependencies /shards/lib lib
COPY --from=asset_build /assets/public public
RUN shards build --production --static --release
RUN mv ./bin/webserver /usr/local/bin/webserver

# Serve the application binary
FROM alpine AS webserver
WORKDIR /app
RUN apk --no-cache add postgresql-client tzdata ca-certificates
COPY --from=lucky_tasks_build /usr/local/bin/lucky /usr/local/bin/lucky
COPY --from=lucky_webserver_build /usr/local/bin/webserver webserver
COPY --from=asset_build /assets/public public

ENV PORT=8080
CMD ["./webserver"]
