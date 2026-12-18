FROM rust:1.94-trixie AS builder
WORKDIR /src
COPY Cargo.* ./
COPY services/api-game-server services/api-game-server
COPY engine engine
RUN --mount=type=secret,id=ca,target=/tmp/trust if [ -f /tmp/trust ]; then export CARGO_HTTP_CAINFO=/tmp/trust; fi; cargo build -j4 --locked --release -p majlis
FROM debian:trixie-slim
COPY --from=builder /src/target/release/majlis /usr/bin/majlis
USER 65534
CMD ["majlis"]
