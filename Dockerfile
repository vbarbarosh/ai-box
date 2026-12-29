# syntax=docker/dockerfile:1

# =============================================================================
# Weekly layers
#
# UBUNTU_REFRESH carries one ISO week. It gates the package layer below, and
# every layer under that one inherits the gate. Each layer here asks its own
# upstream for the current version from inside the layer, so a release that
# appears mid-week rebuilds nothing until the token advances.
# =============================================================================

FROM ubuntu:26.04 AS runtime

ARG DEBIAN_FRONTEND=noninteractive
ARG UBUNTU_REFRESH=manual
ARG WHISPER_MODEL=small
ARG TZ=Europe/Chisinau

# The six versions pinned by hand (Node, Playwright, Puppeteer, Cypress,
# oxipng, ImageMagick) are not here: each is declared just above the step
# that uses it. An ARG is part of every RUN below it, so one declared here
# would expire the package layer at each bump.

# The browsers, the speech model and the agent CLIs are not in the image:
# they live in data/extras on the host, which bin/build fills (extras-fill)
# and bin/run mounts at /opt/extras. These variables are how every tool finds
# them; notes/extras.md has the design. Playwright's browsers have a folder
# for each Ubuntu release, the one in the FROM line: its WebKit is built for
# one release and does not start on another, and Playwright names the
# folder by revision alone, the same on both.
ENV NPM_CONFIG_PREFIX=/home/ubuntu/.local \
    NODE_PATH=/home/ubuntu/.local/lib/node_modules \
    PATH=/home/ubuntu/bin:/opt/extras/npm/current/bin:/home/ubuntu/.local/bin:${PATH} \
    PLAYWRIGHT_BROWSERS_PATH=/opt/extras/ms-playwright/ubuntu26.04 \
    PUPPETEER_EXECUTABLE_PATH=/usr/bin/google-chrome \
    CYPRESS_CACHE_FOLDER=/opt/extras/cypress \
    HF_HOME=/opt/extras/huggingface \
    WHISPER_MODEL=${WHISPER_MODEL}

# Keep distribution packages in one layer. UBUNTU_REFRESH is the only thing
# that expires it, and bin/build advances the token once per UTC week.
#
# The cache mounts carry no sharing=locked. That lock serialises concurrent
# builds of this file, which nobody runs -- and apt already serialises itself
# with its own lock file *inside* the cached directory, so it was a second lock
# around the same thing. The apt one outlives a killed build and has to be
# cleared by hand; buildah's would silently block the next build instead.
# Package archives and indexes stay in BuildKit caches, not the final image.
#
# The tail re-stamps ping's file capability. Ubuntu ships /usr/bin/ping with
# cap_net_raw=ep, and the effective bit is fatal here: podman drops NET_RAW
# from its default bounding set, and the kernel answers execve with EPERM when
# a binary asks for a permitted capability it cannot be given -- ping would not
# start at all, not even to print --help. With the bit cleared ping starts,
# raises the capability itself when the box is given NET_RAW, and otherwise
# falls back to an unprivileged ICMP socket. bin/run opens that fallback with
# --sysctl net.ipv4.ping_group_range.
RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt/lists \
    echo "Ubuntu package refresh: ${UBUNTU_REFRESH}" \
    && mv /etc/apt/apt.conf.d/docker-clean /tmp/docker-clean \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        bc \
        ca-certificates \
        curl \
        ethtool \
        exiftran \
        fd-find \
        ffmpeg \
        file \
        fonts-inter \
        fonts-lato \
        fonts-noto-color-emoji \
        fonts-noto-core \
        fonts-ubuntu \
        g++ \
        git \
        htop \
        iproute2 \
        iputils-ping \
        jq \
        libcap2-bin \
        libjpeg-turbo-progs \
        make \
        man \
        moreutils \
        net-tools \
        optipng \
        parallel \
        pciutils \
        php-bcmath \
        php-cli \
        php-curl \
        php-dev \
        php-gd \
        php-gmp \
        php-intl \
        php-mbstring \
        php-mongodb \
        php-mysql \
        php-pear \
        php-soap \
        php-xml \
        php-zip \
        pngcrush \
        pngquant \
        pv \
        python3-pip \
        ripgrep \
        silversearcher-ag \
        socat \
        tesseract-ocr \
        tesseract-ocr-ron \
        tmux \
        tree \
        unzip \
        vim \
        webp \
        wget \
        zbar-tools \
        zip \
        zopfli \
    && fc-cache -f \
    && fc-match Inter | grep -qi inter \
    && fc-match sans-serif | grep -qi noto \
    && php --version \
    && tesseract --version \
    && zbarimg --version \
    && optipng --version \
    && pngcrush -version \
    && pngquant --version \
    && cwebp -version \
    && zopflipng -h > /dev/null \
    && cjpeg -version \
    && djpeg -version \
    && jpegtran -version \
    && exiftran -h > /dev/null \
    && fdfind --version > /dev/null \
    && tmux -V \
    && bc --version > /dev/null \
    && echo | ts > /dev/null \
    && parallel --version | grep -q "GNU parallel" \
    && setcap cap_net_raw+p /usr/bin/ping \
    && ping -V > /dev/null \
    && mv /tmp/docker-clean /etc/apt/apt.conf.d/docker-clean

# What the build resolved, one name=version per line. Most components below
# ask their upstream for the current release inside the layer, so this file is
# the only record of what a given image carries; `bin/self-check --versions`
# prints it. Owned by ubuntu so the layers that run as ubuntu can append.
RUN install -d -o ubuntu -g ubuntu -m 0755 /etc/ai-box \
    && printf 'ubuntu_refresh=%s\n' "${UBUNTU_REFRESH}" > /etc/ai-box/versions \
    && chown ubuntu:ubuntu /etc/ai-box/versions

# The release directory carries SHASUMS256.txt for every artifact in it, so
# the tarball is checked against its own publisher before it is unpacked.
# The tarball keeps the uid that packed it, 1001, and tar run as root would
# give that uid /usr/local/bin, lib, include and share with everything Node
# puts in them: --no-same-owner leaves them root's.
ARG NODE_VERSION=26.15.1
RUN curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/SHASUMS256.txt" -o /tmp/SHASUMS256.txt \
    && curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz" -o "/tmp/node-v${NODE_VERSION}-linux-x64.tar.xz" \
    && (cd /tmp && grep "  node-v${NODE_VERSION}-linux-x64.tar.xz$" /tmp/SHASUMS256.txt | sha256sum -c -) \
    && tar --no-same-owner -xJf "/tmp/node-v${NODE_VERSION}-linux-x64.tar.xz" -C /usr/local --strip-components=1 \
    && rm "/tmp/node-v${NODE_VERSION}-linux-x64.tar.xz" /tmp/SHASUMS256.txt \
    && node --version \
    && npm --version \
    && echo "node=${NODE_VERSION}" >> /etc/ai-box/versions

# buildah re-creates the parent directory of a cache-mount target as root,
# where BuildKit leaves its owner alone. Restore it before dropping to ubuntu,
# or `USER ubuntu` lands in a home directory it cannot write to.
RUN chown ubuntu:ubuntu /home/ubuntu

USER ubuntu

# npm's download cache is retained by BuildKit for later builds but is not
# committed to the image. The browsers themselves are extras-fill's: neither
# Puppeteer nor Cypress downloads one here.
ARG PLAYWRIGHT_VERSION=1.66.1
ARG PUPPETEER_VERSION=26.3.0
ARG CYPRESS_VERSION=16.6.0
RUN --mount=type=cache,target=/home/ubuntu/.npm,uid=1000,gid=1000 \
    PUPPETEER_SKIP_DOWNLOAD=true CYPRESS_INSTALL_BINARY=0 npm install --global --no-audit --no-fund \
        "playwright@${PLAYWRIGHT_VERSION}" \
        "puppeteer@${PUPPETEER_VERSION}" \
        "cypress@${CYPRESS_VERSION}" \
    && playwright --version \
    && node -e "console.log('Puppeteer ' + require('puppeteer/package.json').version)" \
    && cypress version \
    && printf 'playwright=%s\npuppeteer=%s\ncypress=%s\n' "${PLAYWRIGHT_VERSION}" "${PUPPETEER_VERSION}" "${CYPRESS_VERSION}" >> /etc/ai-box/versions

USER root

# The system libraries of Playwright's browsers, which extras-fill downloads
# into data/extras. Cypress's Electron needs no more than these.
RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt/lists \
    mv /etc/apt/apt.conf.d/docker-clean /tmp/docker-clean \
    && playwright install-deps \
    && mv /tmp/docker-clean /etc/apt/apt.conf.d/docker-clean

# buildah re-creates the parent directory of a cache-mount target as root,
# where BuildKit leaves its owner alone. Restore it before dropping to ubuntu,
# or `USER ubuntu` lands in a home directory it cannot write to.
RUN chown ubuntu:ubuntu /home/ubuntu

USER ubuntu

RUN printf '\n%s\n%s\n' \
        'alias codex="codex -a never -s danger-full-access"' \
        'export PATH="$HOME/bin:$HOME/.local/bin:$PATH"' \
        >> "$HOME/.bashrc"

# OpenCV comes from pip, not apt. resolute's python3-opencv is 4.10, a major
# behind, and the numpy that faster-whisper's layer puts into ~/.local would
# shadow the apt one; the wheel carries a numpy it agrees with. Headless
# because nothing here opens a window.
RUN --mount=type=cache,target=/home/ubuntu/.cache/pip,uid=1000,gid=1000 \
    opencv_version="$(curl -fsSL https://pypi.org/pypi/opencv-python-headless/json | jq -r .info.version)" \
    && python3 -m pip install --user --break-system-packages \
        "opencv-python-headless==${opencv_version}" \
    && python3 -c "import cv2, numpy; print('OpenCV', cv2.__version__, '/ numpy', numpy.__version__)" \
    && echo "opencv-python-headless=${opencv_version}" >> /etc/ai-box/versions

# QR, OCR, and speech-synthesis libraries for ad-hoc node scripts (NODE_PATH
# points here). msedge-tts speaks screencast narration through the Edge voices;
# it needs network at runtime, and writes into a directory that must exist. Its
# published preinstall hook (`npx only-allow pnpm`) rejects every other package
# manager, so it installs with scripts off; the package builds nothing at
# install time.
RUN --mount=type=cache,target=/home/ubuntu/.npm,uid=1000,gid=1000 \
    zxing_version="$(curl -fsSL https://registry.npmjs.org/@zxing%2Flibrary/latest | jq -r .version)" \
    && jsqr_version="$(curl -fsSL https://registry.npmjs.org/jsqr/latest | jq -r .version)" \
    && msedge_tts_version="$(curl -fsSL https://registry.npmjs.org/msedge-tts/latest | jq -r .version)" \
    && tesseract_version="$(curl -fsSL https://registry.npmjs.org/tesseract.js/latest | jq -r .version)" \
    && npm install --global --no-audit --no-fund \
        "@zxing/library@${zxing_version}" \
        "jsqr@${jsqr_version}" \
        "tesseract.js@${tesseract_version}" \
    && npm install --global --no-audit --no-fund --ignore-scripts "msedge-tts@${msedge_tts_version}" \
    && node -e "require('jsqr'); require('@zxing/library'); require('msedge-tts'); console.log('jsqr + zxing + msedge-tts ok')" \
    && printf 'zxing=%s\njsqr=%s\ntesseract.js=%s\nmsedge-tts=%s\n' "${zxing_version}" "${jsqr_version}" "${tesseract_version}" "${msedge_tts_version}" >> /etc/ai-box/versions

# Speech in a recording is unreadable without transcription: faster-whisper
# turns an audio or video track into text. CTranslate2 runs it on the CPU
# without torch, and PyAV reads .mp4/.webm/.mkv directly. The model (~464 MB
# for small) is extras-fill's, so transcription still works offline. Build
# with --build-arg WHISPER_MODEL=base for a smaller, less accurate one.
# av is held below 19: faster-whisper 1.2.1 passes av.open(metadata_errors=),
# which av 19 removed.
RUN --mount=type=cache,target=/home/ubuntu/.cache/pip,uid=1000,gid=1000 \
    faster_whisper_version="$(curl -fsSL https://pypi.org/pypi/faster-whisper/json | jq -r .info.version)" \
    && python3 -m pip install --user --break-system-packages \
        "faster-whisper==${faster_whisper_version}" "av<19" \
    && python3 -c "import faster_whisper; print('faster-whisper', faster_whisper.__version__)" \
    && echo "faster-whisper=${faster_whisper_version}" >> /etc/ai-box/versions

USER root

# Ubuntu 24.04 shipped phpredis 5.3.7, which throws "Redis server went away"
# when Redis::setOption() is called before connect(). Applications that set
# options on a fresh client need 6.x; 26.04 ships 6.2.0, so build the current
# PECL release, a step ahead. stable.txt, not latest.txt: PECL's latest is the
# newest upload of any kind, and a release candidate (6.4.0RC2) came in by it.
RUN redis_version="$(curl -fsSL https://pecl.php.net/rest/r/redis/stable.txt | tr -d '[:space:]')" \
    && yes '' | pecl install "redis-${redis_version}" \
    && php_version="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')" \
    && echo extension=redis.so > "/etc/php/${php_version}/mods-available/redis.ini" \
    && phpenmod redis \
    && php -r 'exit(extension_loaded("redis") ? 0 : 1);' \
    && php -r 'echo "phpredis ", phpversion("redis"), PHP_EOL;' \
    && rm -rf /tmp/pear \
    && echo "phpredis=${redis_version}" >> /etc/ai-box/versions

# installer.sig is the SHA-384 of the installer that getcomposer.org is
# serving, published separately from it -- the check Composer's own
# documented install performs, and the reason this one is sha384sum.
RUN composer_version="$(curl -fsSL https://getcomposer.org/versions | jq -r '.stable[0].version')" \
    && composer_sig="$(curl -fsSL https://composer.github.io/installer.sig | tr -d '[:space:]')" \
    && test -n "${composer_sig}" \
    && curl -fsSL https://getcomposer.org/installer -o /tmp/composer-setup.php \
    && echo "${composer_sig}  /tmp/composer-setup.php" | sha384sum -c - \
    && php /tmp/composer-setup.php \
        --version="${composer_version}" \
        --install-dir=/usr/local/bin \
        --filename=composer \
    && rm /tmp/composer-setup.php \
    && composer --version \
    && echo "composer=${composer_version}" >> /etc/ai-box/versions

RUN curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS -o /tmp/SHA2-256SUMS \
    && curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp -o /usr/local/bin/yt-dlp \
    && (cd /usr/local/bin && grep '  yt-dlp$' /tmp/SHA2-256SUMS | sha256sum -c -) \
    && rm /tmp/SHA2-256SUMS \
    && chmod 0755 /usr/local/bin/yt-dlp \
    && yt-dlp --version \
    && echo "yt-dlp=$(yt-dlp --version)" >> /etc/ai-box/versions

# oxipng is absent from the Ubuntu archive, so it comes from the project's own
# release. GitHub publishes each asset's digest next to the download, so the
# tarball is verified without a checksum copied into this file. The digest is
# asked of GitHub's API, which answers an address with no token 60 times an
# hour; a refusal leaves it empty, and the step says so. Its tarball, too,
# keeps the uid that packed it, 1001: --no-same-owner, as for Node.
ARG OXIPNG_VERSION=10.2.1
RUN oxipng_dir="oxipng-${OXIPNG_VERSION}-x86_64-unknown-linux-musl" \
    && oxipng_digest="$(curl -fsSL "https://api.github.com/repos/oxipng/oxipng/releases/tags/v${OXIPNG_VERSION}" | jq -r --arg name "${oxipng_dir}.tar.gz" '.assets[] | select(.name == $name) | .digest // empty')" \
    && { test -n "${oxipng_digest}" || { echo "error: GitHub's API gave no digest for ${oxipng_dir}.tar.gz: no such release, or its limit of 60 requests an hour for an address with no token; wait and build again" >&2; exit 1; }; } \
    && curl -fsSL "https://github.com/oxipng/oxipng/releases/download/v${OXIPNG_VERSION}/${oxipng_dir}.tar.gz" -o /tmp/oxipng.tar.gz \
    && echo "${oxipng_digest#sha256:}  /tmp/oxipng.tar.gz" | sha256sum -c - \
    && tar --no-same-owner -xzf /tmp/oxipng.tar.gz -C /usr/local/bin --strip-components=1 "${oxipng_dir}/oxipng" \
    && rm /tmp/oxipng.tar.gz \
    && oxipng --version \
    && echo "oxipng=${OXIPNG_VERSION}" >> /etc/ai-box/versions

# tailcat, a netcat over Tailscale's relays, is absent from the Ubuntu archive,
# and its snap is a repackaging that needs snapd, which no container runs: the
# static binary comes from Tailscale's own release, its digest asked of
# GitHub's API as oxipng's above. It is the newest release at each build, not
# a pinned one: the snap on a host updates itself, and a box held back would
# fall behind the tailcat it talks to. The tarball keeps its builder's uid,
# 1001, and tar run as root would give the binary to that uid.
RUN { curl -fsSL https://api.github.com/repos/tailscale/tailcat/releases/latest -o /tmp/tailcat-release.json \
        || { echo "error: GitHub's API gave no newest tailcat release: no network, or its limit of 60 requests an hour for an address with no token; wait and build again" >&2; exit 1; }; } \
    && tailcat_tag="$(jq -r '.tag_name // empty' /tmp/tailcat-release.json)" \
    && tailcat_version="${tailcat_tag#v}" \
    && tailcat_asset="tailcat_${tailcat_version}_linux_amd64.tar.gz" \
    && tailcat_digest="$(jq -r --arg name "${tailcat_asset}" '.assets[] | select(.name == $name) | .digest // empty' /tmp/tailcat-release.json)" \
    && { test -n "${tailcat_digest}" || { echo "error: the newest tailcat release, ${tailcat_tag}, has no ${tailcat_asset} with a digest on GitHub" >&2; exit 1; }; } \
    && curl -fsSL "https://github.com/tailscale/tailcat/releases/download/${tailcat_tag}/${tailcat_asset}" -o /tmp/tailcat.tar.gz \
    && echo "${tailcat_digest#sha256:}  /tmp/tailcat.tar.gz" | sha256sum -c - \
    && tar --no-same-owner -xzf /tmp/tailcat.tar.gz -C /usr/local/bin tailcat \
    && rm /tmp/tailcat-release.json /tmp/tailcat.tar.gz \
    && setpriv --reuid=ubuntu --regid=ubuntu --init-groups tailcat version \
    && echo "tailcat=${tailcat_version}" >> /etc/ai-box/versions

# ast-grep searches and rewrites code by its syntax tree, not its text: a
# pattern like console.log($$$A) skips the same words in a comment or a
# string. Absent from the Ubuntu archive; the binary comes from the project's
# own release, its digest asked of GitHub's API as tailcat's above, the newest
# at each build. Only `ast-grep` is installed: its short alias, `sg`, is the
# name of shadow's command that runs a command as another group.
RUN { curl -fsSL https://api.github.com/repos/ast-grep/ast-grep/releases/latest -o /tmp/ast-grep-release.json \
        || { echo "error: GitHub's API gave no newest ast-grep release: no network, or its limit of 60 requests an hour for an address with no token; wait and build again" >&2; exit 1; }; } \
    && ast_grep_version="$(jq -r '.tag_name // empty' /tmp/ast-grep-release.json)" \
    && ast_grep_asset=app-x86_64-unknown-linux-gnu.zip \
    && ast_grep_digest="$(jq -r --arg name "${ast_grep_asset}" '.assets[] | select(.name == $name) | .digest // empty' /tmp/ast-grep-release.json)" \
    && { test -n "${ast_grep_digest}" || { echo "error: the newest ast-grep release, ${ast_grep_version}, has no ${ast_grep_asset} with a digest on GitHub" >&2; exit 1; }; } \
    && curl -fsSL "https://github.com/ast-grep/ast-grep/releases/download/${ast_grep_version}/${ast_grep_asset}" -o /tmp/ast-grep.zip \
    && echo "${ast_grep_digest#sha256:}  /tmp/ast-grep.zip" | sha256sum -c - \
    && unzip -q -o /tmp/ast-grep.zip ast-grep -d /tmp/ast-grep \
    && install -o root -g root -m 0755 /tmp/ast-grep/ast-grep /usr/local/bin/ast-grep \
    && rm -r /tmp/ast-grep-release.json /tmp/ast-grep.zip /tmp/ast-grep \
    && ast-grep --version \
    && echo "ast-grep=${ast_grep_version}" >> /etc/ai-box/versions

# The only ImageMagick in the image is ImageMagick's own AppImage. Ubuntu
# 26.04 ships 7.1.2-18. Ubuntu 24.04 shipped 6, which answers
# to `convert` and has no `magick` at all, so having both meant which one you
# got depended on which name you typed. No apt package; the AppImage is
# unpacked because the container has no FUSE.
#
# AppRun dispatches on the symlink name only under the FUSE runtime, which
# sets APPIMAGE and ARGV0; unpacked, every name ran the bare `magick`, so
# `identify x.png` had no output file and failed, and `montage`, `composite`
# and `compare` quietly did something else. The legacy names are now a
# one-line wrapper that runs `magick <name>`, the ImageMagick 7 spelling of
# each tool. The probes prove the unpacked tree finds its own coders and that
# `identify` reaches identify.
#
# The AppImage's runtime makes every folder it unpacks 0700 (the one in
# 7.1.2-35 and later: an extract-and-run in /tmp is then private), and here
# root unpacks: the chmod opens the tree to the box's user. The probes run as
# that user, for root walks into a closed folder and the build passed with an
# ImageMagick no box could start.
#
# A release carries one AppImage, named by the architecture alone. Up to
# 7.1.2-35 there were two, -gcc-x86_64 and -clang-x86_64: a version below
# 7.1.2-36 finds no file by the name here, and the step says so.
ARG IMAGEMAGICK_VERSION=7.1.2-38
RUN magick_asset="ImageMagick-${IMAGEMAGICK_VERSION}-x86_64.AppImage" \
    && magick_digest="$(curl -fsSL "https://api.github.com/repos/ImageMagick/ImageMagick/releases/tags/${IMAGEMAGICK_VERSION}" | jq -r --arg name "${magick_asset}" '.assets[] | select(.name == $name) | .digest // empty')" \
    && { test -n "${magick_digest}" || { echo "error: GitHub's API gave no digest for ${magick_asset}: no such release, or its limit of 60 requests an hour for an address with no token; wait and build again" >&2; exit 1; }; } \
    && curl -fsSL "https://github.com/ImageMagick/ImageMagick/releases/download/${IMAGEMAGICK_VERSION}/${magick_asset}" -o /tmp/magick.AppImage \
    && echo "${magick_digest#sha256:}  /tmp/magick.AppImage" | sha256sum -c - \
    && chmod 0755 /tmp/magick.AppImage \
    && cd /opt \
    && /tmp/magick.AppImage --appimage-extract > /dev/null \
    && mv /opt/squashfs-root /opt/imagemagick \
    && chmod -R a+rX /opt/imagemagick \
    && rm /tmp/magick.AppImage \
    && ln -s /opt/imagemagick/AppRun /usr/local/bin/magick \
    && printf '#!/bin/sh\nexec /opt/imagemagick/AppRun "$(basename "$0")" "$@"\n' > /opt/imagemagick/legacy \
    && chmod 0755 /opt/imagemagick/legacy \
    && for name in convert identify mogrify composite montage compare; do \
        ln -s /opt/imagemagick/legacy "/usr/local/bin/${name}" || exit 1; \
    done \
    && setpriv --reuid=ubuntu --regid=ubuntu --init-groups sh -c \
        'magick -version && convert -version && magick -size 8x8 gradient:red-blue /tmp/probe.webp && identify /tmp/probe.webp' \
    && rm /tmp/probe.webp \
    && echo "imagemagick=${IMAGEMAGICK_VERSION}" >> /etc/ai-box/versions

# The container engine, daemon NOT included. Podman is daemonless and runs
# unprivileged, so the environment needs neither --privileged nor a bound-in
# socket, and nothing has to boot before the shell is usable. `podman-docker`
# installs a real `docker` command, so tooling inside is unchanged.
RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt/lists \
    mv /etc/apt/apt.conf.d/docker-clean /tmp/docker-clean \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        aardvark-dns \
        buildah \
        crun \
        fuse-overlayfs \
        iptables \
        libcap2-bin \
        netavark \
        nftables \
        passt \
        podman \
        podman-compose \
        podman-docker \
        slirp4netns \
        uidmap \
    && mv /tmp/docker-clean /etc/apt/apt.conf.d/docker-clean \
    && docker --version \
    && podman --version \
    && printf 'podman=%s\npodman-compose=%s\n' "$(dpkg-query -W -f='${Version}' podman)" "$(dpkg-query -W -f='${Version}' podman-compose)" >> /etc/ai-box/versions

# Ubuntu ships newuidmap/newgidmap setuid-root; Fedora ships them with file
# capabilities. Only the capability form can write a NESTED uid_map, which is
# what the inner engine needs when it re-execs itself into a user namespace.
# Without this the inner `docker` dies with "newuidmap: ... Operation not
# permitted". This is the one Ubuntu-specific trap in the whole setup.
RUN setcap cap_setuid+ep /usr/bin/newuidmap \
    && setcap cap_setgid+ep /usr/bin/newgidmap \
    && chmod u-s /usr/bin/newuidmap /usr/bin/newgidmap

# A subordinate range for `ubuntu`, carved out of the range the OUTER rootless
# container already maps. 1000 is skipped because that is ubuntu itself.
RUN printf 'ubuntu:1:999\nubuntu:1001:64535\n' > /etc/subuid \
    && printf 'ubuntu:1:999\nubuntu:1001:64535\n' > /etc/subgid

# The container configuration itself is copied in at the end of the file, with
# the rest of the local content. Only this marker -- which suppresses the
# "emulate Docker CLI using podman" notice -- depends on nothing outside.
RUN touch /etc/containers/nodocker

# No `usermod -aG docker ubuntu`: there is no daemon and no socket to be
# granted access to. Membership in a docker group was itself root-equivalent.

# Chrome's files are extras-fill's, unpacked into data/extras/chrome; the
# image keeps only what they need from the system: the package's Depends, read
# from the same repository metadata the fill downloads it by, and installed
# without the package. So the paths are Chrome's usual ones --
# /opt/google/chrome, /usr/bin/google-chrome -- and lead into /opt/extras.
#
# It is the only Chrome in the image. Puppeteer would otherwise download its
# own, the same browser a couple of patch releases behind, so
# PUPPETEER_EXECUTABLE_PATH points it here; extras-fill checks that it does.
# /usr/bin/google-chrome is the guard in files/bin.ai, which says what is
# missing when data/extras has no Chrome.
#
# The package list is checked before it is believed. Google signs the
# repository's Release file, and Release carries the SHA-256 of Packages.
# gpgv, which apt brings, verifies the signature; the last field of its
# VALIDSIG line is the fingerprint of the primary key, compared with the one
# written here, so a key served beside the list proves nothing by being
# there. extras-fill checks the same way before it takes the package.
RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt/lists \
    curl -fsSL https://dl.google.com/linux/linux_signing_key.pub -o /tmp/google.asc \
    && awk '/^-----BEGIN PGP PUBLIC KEY BLOCK-----$/ { body = 1; next } /^-----END PGP PUBLIC KEY BLOCK-----$/ { body = 0 } body && NF && !/^=/ && !/:/' /tmp/google.asc | base64 -d > /tmp/google.gpg \
    && curl -fsSL https://dl.google.com/linux/chrome/deb/dists/stable/InRelease -o /tmp/InRelease \
    && gpgv --keyring /tmp/google.gpg --status-fd 3 --output /tmp/Release /tmp/InRelease 3> /tmp/gpgv.status \
    && grep -q '^\[GNUPG:\] VALIDSIG .* EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796$' /tmp/gpgv.status \
    && curl -fsSL https://dl.google.com/linux/chrome/deb/dists/stable/main/binary-amd64/Packages -o /tmp/Packages \
    && packages_sha256="$(awk '/^SHA256:$/ { sha = 1; next } sha && $3 == "main/binary-amd64/Packages" { print $1; exit }' /tmp/Release)" \
    && test -n "${packages_sha256}" \
    && echo "${packages_sha256}  /tmp/Packages" | sha256sum -c - \
    && chrome_depends="$(awk '/^Package: google-chrome-stable$/ { stable=1 } stable && /^Depends:/ { sub(/^Depends: /, ""); print; exit }' /tmp/Packages)" \
    && test -n "${chrome_depends}" \
    && rm /tmp/Packages /tmp/Release /tmp/InRelease /tmp/google.asc /tmp/google.gpg /tmp/gpgv.status \
    && mv /etc/apt/apt.conf.d/docker-clean /tmp/docker-clean \
    && apt-get update \
    && apt-get satisfy -y --no-install-recommends "${chrome_depends}" \
    && mv /tmp/docker-clean /etc/apt/apt.conf.d/docker-clean \
    && install -d -m 0755 /opt/google /opt/extras \
    && ln -s /opt/extras/chrome/current /opt/google/chrome \
    && ln -s /usr/local/bin/google-chrome /usr/bin/google-chrome

# Times shown by the shell, by build tools, and by recorded output are the local
# times of the people reading them. tzdata arrives with the packages above, so
# only the machine-wide selection is left to make. It is an ARG like every
# other knob: --build-arg TZ=Europe/Berlin, or edit the default at the top.
ENV TZ=${TZ}

RUN ln -sf /usr/share/zoneinfo/${TZ} /etc/localtime \
    && echo "${TZ}" > /etc/timezone \
    && date

# The cache mounts above leave /home/ubuntu owned by root under buildah, and
# no `USER ubuntu` follows to trip over it -- the entrypoint drops to ubuntu at
# run time instead. Hand the home directory back here, or the runtime user
# opens a shell in a home it cannot write to.
#
# ~/.cache and ~/.npm too, made here if missing: buildah 1.33 leaves them
# behind as root after the pip and npm cache mounts, podman 5.7's buildah
# leaves nothing. Chrome and Chromium die at launch without a writable
# ~/.cache and ~/.config.
#
# ~/.codex and ~/.claude are made in the same breath, owned by ubuntu: they
# are the mountpoints bin/run binds the host's agent state onto.
RUN install -d -m 0755 /home/ubuntu/.cache /home/ubuntu/.npm /home/ubuntu/.codex /home/ubuntu/.claude \
    && chown ubuntu:ubuntu /home/ubuntu /home/ubuntu/.cache /home/ubuntu/.npm /home/ubuntu/.codex /home/ubuntu/.claude

# A project that pins an older Playwright needs that release's Chromium, the
# full browser and its headless shell; extras-fill installs them beside the
# current browsers.
ENV PLAYWRIGHT_PINNED_VERSION=1.61.1

# What lives in data/extras is recorded by extras-fill in a file of its own,
# in the same format; this line points there.
RUN echo '# browsers, speech model, agent CLIs and SDK: /opt/extras/versions' >> /etc/ai-box/versions

# The mountpoint for the read-only shared image store. Both storage configs
# name it, so it has to exist even when nothing is mounted over it -- otherwise
# the inner engine refuses to start with "can't stat imageStore dir".
RUN mkdir -p \
        /var/lib/shared/overlay-images \
        /var/lib/shared/overlay-layers \
        /var/lib/shared/overlay-containers \
    && touch \
        /var/lib/shared/overlay-images/images.lock \
        /var/lib/shared/overlay-layers/layers.lock \
        /var/lib/shared/overlay-containers/containers.lock

# COPY creates a missing parent directory owned by root, so ~/.config/containers
# is made here, before the user config below lands in it. `install -d` gives
# only the last directory the owner, so ~/.config is named on its own.
RUN install -d -o ubuntu -g ubuntu -m 0755 /home/ubuntu/.config /home/ubuntu/.config/containers

# Also set here, not only in the entrypoint: a `podman exec` into a running
# environment does not pass through the entrypoint, and an inner engine with no
# runtime directory drops its pause-process file into $PWD -- which is /app,
# the mounted host workspace.
ENV XDG_RUNTIME_DIR=/run/user/1000

# The gateway of PROXY=tor and PROXY=<server> (bin/run): Tor, ssh for the
# tunnel to your own server, and Privoxy, the HTTP proxy in front of either.
# A box started with PROXY runs none of them; a second container of this
# image does, the box's only way out. Late in the file, so adding them
# rebuilds only the few layers below.
#
# hadolint's DL3001 holds that ssh has no use in a container. Here it is the
# gateway's tunnel, and `ssh -V` shows it starts, as each tool's step does:
# the rule is set aside for this step alone, by the comment right above RUN.
# hadolint ignore=DL3001
RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt/lists \
    mv /etc/apt/apt.conf.d/docker-clean /tmp/docker-clean \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        openssh-client \
        privoxy \
        tor \
    && mv /tmp/docker-clean /etc/apt/apt.conf.d/docker-clean \
    && tor --version \
    && privoxy --version \
    && ssh -V \
    && printf 'tor=%s\nprivoxy=%s\nopenssh-client=%s\n' "$(dpkg-query -W -f='${Version}' tor)" "$(dpkg-query -W -f='${Version}' privoxy)" "$(dpkg-query -W -f='${Version}' openssh-client)" >> /etc/ai-box/versions

# `stat` is GNU's. Ubuntu 26.04 gives the usual names to the Rust coreutils and
# has GNU's beside them, this one as gnustat. The Rust stat (0.10.0) passes a
# time through a floating-point number, so the last of its nanoseconds are
# wrong, and Codex goes by them: its installer notes the time of the link to the
# current version, and Codex, finding another there, takes the note for stale
# and never deletes an old version, 480 MB each. The Rust coreutils have
# corrected it since: this step goes once Ubuntu has that release.
RUN ln -s /usr/bin/gnustat /usr/local/bin/stat \
    && touch -d @1767323045.123456789 /tmp/stat-probe \
    && test "$(stat -c %.9Y /tmp/stat-probe)" = 1767323045.123456789 \
    && rm /tmp/stat-probe

# =============================================================================
# Local content
#
# Every COPY in the file is here, after the last download and the last package.
# A file under files/ changes far more often than anything above, and these
# layers are the only ones its edit invalidates: the rebuild copies a few
# kilobytes and re-uses the rest of the image. COPY defaults to root ownership
# even though the runtime user is ubuntu, so each one names its own.
# =============================================================================

# The whole directory goes to ~/bin, which the PATH above already carries, so
# every helper here is on the PATH without a COPY per script.
COPY --chown=1000:1000 --chmod=0755 files/bin/ /home/ubuntu/bin/

# Tools the assistant reaches for: `tts` speaks narration, `transcribe` reads it
# back out of a recording, `google-chrome` starts the Chrome in /opt/extras,
# `sudo` says there is none and names apt-install instead.
COPY --chown=0:0 --chmod=0755 files/bin.ai/ /usr/local/bin/

# apt-install, the box's one way to root: it installs Ubuntu's packages and
# does nothing else (its source says how). Linux ignores the setuid bit on a
# script, so it is C, built here; the source stays beside it for any agent to
# read.
COPY --chown=0:0 --chmod=0644 files/apt-install.c /usr/local/src/apt-install.c
RUN gcc -O2 -Wall -Wextra -Werror -o /usr/local/bin/apt-install /usr/local/src/apt-install.c \
    && chmod 4755 /usr/local/bin/apt-install \
    && /usr/local/bin/apt-install --help > /dev/null

# Claude Code reads this file in every session, wherever it starts: the line
# about apt-install reaches every Claude in every box.
COPY --chown=0:0 --chmod=0644 files/claude-code/CLAUDE.md /etc/claude-code/CLAUDE.md

# A drop-in, not a replacement: overwriting /etc/containers/containers.conf
# discards the distro's own settings (helper binary paths among them) and the
# inner engine then cannot find netavark.
COPY --chown=0:0 --chmod=0644 files/containers/99-nested.conf /etc/containers/containers.conf.d/99-nested.conf
COPY --chown=0:0 --chmod=0644 files/containers/storage.conf    /etc/containers/storage.conf
COPY --chown=0:0 --chmod=0644 files/containers/registries.conf /etc/containers/registries.conf
COPY --chown=1000:1000 --chmod=0644 files/containers/storage-user.conf /home/ubuntu/.config/containers/storage.conf

COPY --chmod=0755 files/docker-entrypoint /usr/local/bin/docker-entrypoint

# A UTF-8 locale for the programs in the box. With no LANG the C locale is
# ASCII ("ANSI_X3.4-1968"): a tool that asks the locale takes a non-ASCII
# letter for two characters, and the shell's line editing breaks on one.
# C.UTF-8 is in glibc itself, so no locales package. Set here, last: an ENV
# higher up would rebuild every layer below it.
ENV LANG=C.UTF-8

WORKDIR /app
# The entrypoint runs as root until it drops privileges, and the PATH set
# above begins with two folders a box can write. Its own commands are looked
# up on the system's PATH; the box's is handed over for the program it starts.
ENTRYPOINT ["/bin/bash", "-c", "AI_BOX_PATH=\"$PATH\" PATH=/usr/sbin:/usr/bin:/sbin:/bin exec /usr/local/bin/docker-entrypoint \"$@\"", "docker-entrypoint"]
CMD ["bash"]
