# syntax=docker/dockerfile:1
# check=error=true

# Production container image for Docker, Podman, Kubernetes, OpenShift, and VMware Tanzu.
# Runs as a non-root user on unprivileged port 3000 with OpenShift arbitrary-UID (GID 0) support.
#
# Build:
#   docker build -t powerdns-admin:latest .
#   # or: podman build -t powerdns-admin:latest .
#
# Run:
#   docker run -d -p 3000:3000 \
#     -e SECRET_KEY_BASE=$(openssl rand -hex 64) \
#     -v powerdns_admin_storage:/rails/storage \
#     --name powerdns-admin powerdns-admin:latest

ARG RUBY_VERSION=4.0.10
FROM docker.io/library/ruby:${RUBY_VERSION}-slim AS base

WORKDIR /rails

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 libvips sqlite3 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development:test" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so" \
    PORT="3000" \
    RAILS_SERVE_STATIC_FILES="true"

# Throw-away build stage to keep final image small
FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libvips libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .

RUN bundle exec bootsnap precompile -j 1 app/ lib/

# Precompile Tailwind CSS and Propshaft assets without requiring SECRET_KEY_BASE
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

# Final runtime stage
FROM base

# Create non-root user (UID 1000) in GID 0 so the image works on:
# - Docker / Podman (UID 1000)
# - Kubernetes / VMware Tanzu (runAsNonRoot: true)
# - OpenShift restricted-v2 SCC (arbitrary UID with GID 0)
RUN useradd rails --uid 1000 --gid 0 --create-home --shell /bin/bash

COPY --chown=1000:0 --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=1000:0 --from=build /rails /rails

# Ensure runtime writable directories (including SQLite storage mount) are group-writable for GID 0
RUN mkdir -p /rails/storage /rails/tmp/pids /rails/tmp/cache /rails/log && \
    chown -R 1000:0 /rails/storage /rails/tmp /rails/log /rails/db && \
    chmod -R g=u /rails/storage /rails/tmp /rails/log /rails/db

USER 1000:0

VOLUME ["/rails/storage"]

ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 3000
CMD ["./bin/rails", "server", "-b", "0.0.0.0"]
