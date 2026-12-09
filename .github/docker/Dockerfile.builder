FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Shanghai \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

RUN apt-get update -qq && \
    apt-get install -y -qq --no-install-recommends \
      bc \
      binutils-aarch64-linux-gnu \
      binutils-arm-linux-gnueabi \
      bison \
      bsdextrautils \
      build-essential \
      bzip2 \
      ca-certificates \
      ccache \
      cpio \
      curl \
      device-tree-compiler \
      diffutils \
      file \
      findutils \
      flex \
      g++-aarch64-linux-gnu \
      gawk \
      gcc-aarch64-linux-gnu \
      gcc-arm-linux-gnueabi \
      git \
      gzip \
      jq \
      libgnutls28-dev \
      libncurses-dev \
      libssl-dev \
      nodejs \
      npm \
      openssl \
      patch \
      perl \
      pkg-config \
      python-is-python3 \
      python3 \
      python3-dev \
      python3-pil \
      python3-pyelftools \
      python3-setuptools \
      python3-yaml \
      qemu-user-static \
      rename \
      rsync \
      sudo \
      tar \
      tzdata \
      u-boot-tools \
      unzip \
      uuid-dev \
      wget \
      xxd \
      xz-utils \
      zip \
      zlib1g-dev \
      zstd && \
    ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime && \
    echo "${TZ}" > /etc/timezone && \
    git config --system safe.directory '*' && \
    rm -rf /var/lib/apt/lists/*

RUN mkdir -p /usr/local/lib/ccache && \
    for bin in gcc g++ cc c++ aarch64-linux-gnu-gcc aarch64-linux-gnu-g++ arm-linux-gnueabi-gcc arm-linux-gnueabi-g++; do \
      ln -sf /usr/bin/ccache "/usr/local/lib/ccache/${bin}"; \
    done

COPY uboot-mtk-20250711/failsafe/embedded/package.json /opt/failsafe-embedded/package.json
RUN cd /opt/failsafe-embedded && \
    npm install --no-audit --no-fund && \
    npm cache clean --force && \
    chmod -R a+rX /opt/failsafe-embedded

ENV PATH="/usr/local/lib/ccache:${PATH}" \
    NODE_PATH="/opt/failsafe-embedded/node_modules" \
    CCACHE_DIR="/ccache" \
    CCACHE_COMPRESS="true" \
    CCACHE_MAXSIZE="2G" \
    CCACHE_COMPILERCHECK="content" \
    CCACHE_NOHASHDIR="true"
