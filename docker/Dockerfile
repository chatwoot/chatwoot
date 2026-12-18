# pre-build stage
FROM node:24.22.1-alpine as node

# npm and corepack are only needed to build assets and to install pnpm in
# non-production images; production only runs the node binary
FROM node AS node-modules
ARG RAILS_ENV=production
RUN if [ "$RAILS_ENV" = "production" ]; then \
  rm -rf /usr/local/lib/node_modules/* \
  && rm -f /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack; \
  fi

FROM ruby:3.4.13-alpine3.23 AS libvips
ARG LIBVIPS_VERSION=8.18.7
ARG LIBVIPS_SHA256=5baaead3b0bb20ffdb9e9ff09aa9fda08620923df77b63b436654cb5e0b3bf94
RUN apk add --no-cache build-base meson pkgconf curl xz \
  glib-dev expat-dev libjpeg-turbo-dev libspng-dev libwebp-dev tiff-dev cgif-dev \
  libexif-dev lcms2-dev libimagequant-dev highway-dev \
  && curl -fsSL "https://github.com/libvips/libvips/releases/download/v${LIBVIPS_VERSION}/vips-${LIBVIPS_VERSION}.tar.xz" -o /tmp/vips.tar.xz \
  && echo "${LIBVIPS_SHA256}  /tmp/vips.tar.xz" | sha256sum -c - \
  && tar -xf /tmp/vips.tar.xz -C /tmp \
  && meson setup /tmp/vips-build "/tmp/vips-${LIBVIPS_VERSION}" --prefix=/usr/local --libdir=lib \
    --buildtype=release -Db_ndebug=true -Dauto_features=disabled -Dintrospection=disabled -Dcplusplus=false -Dmodules=disabled \
    -Dzlib=enabled -Djpeg=enabled -Dspng=enabled -Dwebp=enabled -Dtiff=enabled -Dcgif=enabled -Dexif=enabled \
    -Dlcms=enabled -Dimagequant=enabled -Dhighway=enabled \
  && meson compile -C /tmp/vips-build \
  && DESTDIR=/libvips meson install --strip -C /tmp/vips-build \
  && rm -rf /libvips/usr/local/include /libvips/usr/local/share /libvips/usr/local/lib/pkgconfig

FROM ruby:3.4.13-alpine3.23 AS pre-builder

ARG NODE_VERSION="24.22.1"
ARG PNPM_VERSION="10.2.0"
ENV NODE_VERSION=${NODE_VERSION}
ENV PNPM_VERSION=${PNPM_VERSION}

# ARG default to production settings
# For development docker-compose file overrides ARGS
ARG BUNDLE_WITHOUT="development:test"
ENV BUNDLE_WITHOUT ${BUNDLE_WITHOUT}
ENV BUNDLER_VERSION=2.5.16

ARG RAILS_SERVE_STATIC_FILES=true
ENV RAILS_SERVE_STATIC_FILES ${RAILS_SERVE_STATIC_FILES}

ARG RAILS_ENV=production
ENV RAILS_ENV ${RAILS_ENV}

ARG NODE_OPTIONS="--max-old-space-size=4096 --openssl-legacy-provider"
ENV NODE_OPTIONS ${NODE_OPTIONS}

ENV BUNDLE_PATH="/gems"

RUN apk update && apk add --no-cache \
  openssl \
  tar \
  build-base \
  tzdata \
  postgresql-dev \
  postgresql-client \
  git \
  curl \
  xz \
  && mkdir -p /var/app \
  && gem install bundler -v "$BUNDLER_VERSION"

COPY --from=node /usr/local/bin/node /usr/local/bin/
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx

RUN npm install -g pnpm@${PNPM_VERSION}

RUN echo 'export PNPM_HOME="/root/.local/share/pnpm"' >> /root/.shrc \
  && echo 'export PATH="$PNPM_HOME:$PATH"' >> /root/.shrc \
  && export PNPM_HOME="/root/.local/share/pnpm" \
  && export PATH="$PNPM_HOME:$PATH" \
  && pnpm --version

# Persist the environment variables in Docker
ENV PNPM_HOME="/root/.local/share/pnpm"
ENV PATH="$PNPM_HOME:$PATH"

WORKDIR /app

COPY Gemfile Gemfile.lock ./

# natively compile grpc and protobuf to support alpine musl (dialogflow-docker workflow)
# https://github.com/googleapis/google-cloud-ruby/issues/13306
# adding xz as nokogiri was failing to build libxml
# https://github.com/chatwoot/chatwoot/issues/4045
COPY --from=libvips /libvips/usr/local/ /usr/local/
RUN apk update && apk add --no-cache build-base musl ruby-full ruby-dev gcc make musl-dev openssl openssl-dev g++ linux-headers xz \
  glib expat libjpeg-turbo libspng libwebp libwebpmux libwebpdemux tiff cgif libexif lcms2 libimagequant libhwy
RUN bundle config set --local force_ruby_platform true

# Do not install development or test gems in production
RUN if [ "$RAILS_ENV" = "production" ]; then \
  bundle config set without 'development test'; bundle install -j 4 -r 3; \
  else bundle install -j 4 -r 3; \
  fi

COPY package.json pnpm-lock.yaml ./
RUN pnpm i

COPY . /app

# creating a log directory so that image wont fail when RAILS_LOG_TO_STDOUT is false
# https://github.com/chatwoot/chatwoot/issues/701
RUN mkdir -p /app/log

# generate production assets if production environment
RUN if [ "$RAILS_ENV" = "production" ]; then \
  SECRET_KEY_BASE_DUMMY=1 RAILS_LOG_TO_STDOUT=enabled bundle exec rake assets:precompile \
  && rm -rf spec tests node_modules tmp/cache tmp/local_secret.txt; \
  fi

# Generate .git_sha file with current commit hash.
# Source tarballs and some CI checkouts have no .git. Mirror the check in
# config/initializers/git_sha.rb and fall back to the value it already reports,
# rather than failing the build. A .git that git cannot read still fails loudly.
RUN if [ -d .git ]; then git rev-parse HEAD > /app/.git_sha; else echo "unknown" > /app/.git_sha; fi

# Remove unnecessary files
RUN rm -rf /gems/ruby/3.4.0/cache/*.gem \
  && find /gems/ruby/3.4.0/gems/ \( -name "*.c" -o -name "*.o" \) -delete \
  && rm -rf .git \
  && rm .gitignore

# final build stage
FROM ruby:3.4.13-alpine3.23

ARG NODE_VERSION="24.22.1"
ARG PNPM_VERSION="10.2.0"
ENV NODE_VERSION=${NODE_VERSION}
ENV PNPM_VERSION=${PNPM_VERSION}

ARG BUNDLE_WITHOUT="development:test"
ENV BUNDLE_WITHOUT ${BUNDLE_WITHOUT}
ENV BUNDLER_VERSION=2.5.16

ARG EXECJS_RUNTIME="Disabled"
ENV EXECJS_RUNTIME ${EXECJS_RUNTIME}

ARG RAILS_SERVE_STATIC_FILES=true
ENV RAILS_SERVE_STATIC_FILES ${RAILS_SERVE_STATIC_FILES}

ARG BUNDLE_FORCE_RUBY_PLATFORM=1
ENV BUNDLE_FORCE_RUBY_PLATFORM ${BUNDLE_FORCE_RUBY_PLATFORM}

ARG RAILS_ENV=production
ENV RAILS_ENV ${RAILS_ENV}
ENV BUNDLE_PATH="/gems"

COPY --from=libvips /libvips/usr/local/ /usr/local/

# apk upgrade picks up Alpine security fixes released after the base image
RUN apk update && apk upgrade --no-cache && apk add --no-cache \
  build-base \
  openssl \
  tzdata \
  postgresql-client \
  imagemagick \
  git \
  glib expat libjpeg-turbo libspng libwebp libwebpmux libwebpdemux tiff cgif libexif lcms2 libimagequant libhwy \
  && gem install bundler -v "$BUNDLER_VERSION"

# Restrict libvips to its trusted image loaders when generating variants
ENV VIPS_BLOCK_UNTRUSTED=1

COPY --from=node /usr/local/bin/node /usr/local/bin/
COPY --from=node-modules /usr/local/lib/node_modules /usr/local/lib/node_modules

RUN if [ "$RAILS_ENV" != "production" ]; then \
  apk add --no-cache curl \
  && ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
  && npm install -g pnpm@${PNPM_VERSION} \
  && pnpm --version; \
  fi

COPY --from=pre-builder /gems/ /gems/
COPY --from=pre-builder /app /app

# Copy .git_sha file from pre-builder stage
COPY --from=pre-builder /app/.git_sha /app/.git_sha

WORKDIR /app

EXPOSE 3000
