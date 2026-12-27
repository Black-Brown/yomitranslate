# syntax=docker/dockerfile:1
# Build stage
FROM rust:1-bookworm AS builder
WORKDIR /app

# Dependency cache layer
COPY Cargo.toml Cargo.lock ./
COPY apps/server/Cargo.toml apps/server/Cargo.toml
RUN mkdir -p apps/server/src \
    && printf "fn main(){}\n" > apps/server/src/main.rs \
    && printf "pub fn _dummy(){}\n" > apps/server/src/lib.rs
RUN cargo build --release -p yomitranslate-server || true
RUN rm -rf apps/server/src

# Real source (migrations must exist at compile time for sqlx::migrate!)
COPY migrations migrations
COPY apps/server/src apps/server/src
RUN touch apps/server/src/main.rs apps/server/src/lib.rs \
    && cargo build --release -p yomitranslate-server

# Runtime stage
FROM debian:bookworm-slim
WORKDIR /app
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /app/target/release/yomitranslate-server /usr/local/bin/yomitranslate-server
# Migrations are embedded at compile time (sqlx::migrate!), copied only for ops/reference.
COPY migrations /app/migrations

ENV SERVER_HOST=0.0.0.0
ENV SERVER_PORT=3000
ENV RUST_LOG=info,yomitranslate_server=info,sqlx=warn
EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD curl -fsS http://127.0.0.1:${SERVER_PORT}/api/v1/health || exit 1

CMD ["yomitranslate-server"]
