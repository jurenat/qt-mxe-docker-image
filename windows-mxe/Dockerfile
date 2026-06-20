# syntax=docker/dockerfile:1
ARG BASE_IMAGE=qt-base:latest

# Windows cross-compilation image. MXE (MinGW) has no binary-install alternative,
# so Qt is built from source here. Module selection is driven by the same shared
# QT_MODULES arg the Linux image gets, mapped to MXE's qt6-<name> package names.
#
# One Dockerfile, two images, selected with MXE_LINK:
#   * MXE_LINK=shared -> x86_64-w64-mingw32.shared: Qt as DLLs. Build your
#       dynamically linked application with it.
#   * MXE_LINK=static -> x86_64-w64-mingw32.static: static Qt, for building a
#       single self-contained executable.
#
# Both images also ship the official Qt Installer Framework builds (via aqt):
# the Linux tools that run in the pipeline and the Windows installerbase.exe,
# which Qt already ships statically linked. Either image can pack an installer.
#
# Usage:
#   app:       x86_64-w64-mingw32.${MXE_LINK}-cmake, x86_64-w64-mingw32.${MXE_LINK}-qt6-qmake
#   installer: binarycreator -t "$IFW_INSTALLERBASE" -c config/config.xml -p packages setup.exe
#
# Resumable build: MXE builds inside a BuildKit cache mount (id mxe-<branch>-<link>),
# which survives a failed build. Re-running the same `docker build` continues where
# it stopped -- MXE skips every package that is already installed. Note that
# `docker build --no-cache` and `docker builder prune` drop that cache.

# ---------------------------------------------------------------------------
# Host packages MXE needs (see docs/index.html of the MXE branch). Shared by the
# builder and the final image so the toolchain keeps working at runtime.
FROM ${BASE_IMAGE} AS deps

ARG MXE_PKGS="autoconf automake autopoint bash bison bzip2 clang flex g++ g++-multilib gettext git gperf intltool libc6-dev-i386 libclang-dev libgdk-pixbuf-2.0-dev libltdl-dev libgl-dev libpcre2-dev libssl-dev libtool-bin libxml-parser-perl llvm-dev lzip make openssl p7zip-full patch perl python3 python3-mako python3-packaging python3-pkg-resources python3-setuptools python3-yaml python-is-python3 ruby sed sqlite3 unzip xz-utils"

RUN apt update && apt install --no-install-recommends -y ${MXE_PKGS} \
    && apt-get -qq clean && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
FROM deps AS builder

ARG MXE_LINK=shared                # "shared" or "static"
# Upstream MXE master already has Qt 6.12.1 and GCC 15. The fork branch adds only
# the host Qt gRPC/Protobuf code generators (qt_add_protobuf / qt_add_grpc) and
# protobuf 21.12; switch to https://github.com/mxe/mxe.git master once merged.
ARG MXE_REPO=https://github.com/jurenat/mxe.git
ARG MXE_BRANCH=qt6-qtgrpc-generators
ARG QT_MODULES=""                  # SHARED arg (same value the Linux image gets). Maps to qt6-<name>.
                                   #   "all" = full qt6 meta-package; "" = qtbase only.
ARG MXE_QT_PKGS=""                 # explicit MXE package-list override (escape hatch); wins if set.

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Map the shared QT_MODULES to MXE package names. Add-on packages depend on
# qt6-qtbase, so listing it explicitly is harmless and keeps "" meaning "base".
# No MXE_PLUGIN_DIRS: the MXE branch defaults to GCC 15 (MXE_GCC_ID := gcc15),
# built as part of the virtual `cc` package. ccache is disabled (MXE_USE_CCACHE=):
# the cache mount already preserves finished packages, and ccache would only
# leave wrapper symlinks pointing into a directory the image does not ship.
#
# If a package fails, the tail of its MXE log is printed, because /mxe/log is
# not reachable after a failed RUN.
RUN --mount=type=cache,id=mxe-${MXE_BRANCH}-${MXE_LINK},target=/mxe,sharing=locked \
    case "${MXE_LINK}" in shared|static) ;; \
      *) echo "ERROR: MXE_LINK must be 'shared' or 'static', got '${MXE_LINK}'"; exit 1 ;; \
    esac && \
    MXE_TARGETS="x86_64-w64-mingw32.${MXE_LINK}" && \
    if [ -d /mxe/.git ]; then \
        echo "==> Resuming MXE build in cached /mxe" && \
        git -C /mxe remote set-url origin "${MXE_REPO}" && \
        git -C /mxe fetch origin "${MXE_BRANCH}" && \
        git -C /mxe checkout -qf FETCH_HEAD; \
    else \
        git clone -b "${MXE_BRANCH}" "${MXE_REPO}" /mxe; \
    fi && \
    cd /mxe && \
    if [ -n "${MXE_QT_PKGS}" ]; then MXEPKGS="${MXE_QT_PKGS}"; \
    elif [ "${QT_MODULES}" = "all" ]; then MXEPKGS="qt6"; \
    elif [ -n "${QT_MODULES}" ]; then \
        MXEPKGS="qt6-qtbase $(echo "${QT_MODULES}" | tr ',' ' ' | sed 's/[^ ][^ ]*/qt6-&/g')"; \
    else MXEPKGS="qt6-qtbase"; fi && \
    echo "==> MXE_TARGETS=${MXE_TARGETS} packages: libiconv ${MXEPKGS}" && \
    { make MXE_TARGETS="${MXE_TARGETS}" MXE_USE_CCACHE= -j"$(nproc)" JOBS="$(nproc)" \
          libiconv ${MXEPKGS} 2>&1 | tee /tmp/mxe-build.out \
      || { sed -n 's/.*\[log\] *//p' /tmp/mxe-build.out | sort -u | while read -r l; do \
               [ -f "$l" ] || continue; \
               echo "================ $l: error lines"; \
               grep -n -E 'ERROR|Error|error:' "$l" | tail -n 40; \
               echo "================ $l: last 80 lines"; \
               tail -n 80 "$l"; \
           done; exit 1; }; } && \
    # Fail the build if the image would not be usable for its purpose.
    if [ "${MXE_LINK}" = "shared" ]; then \
        test -f /mxe/usr/${MXE_TARGETS}/qt6/bin/Qt6Core.dll \
            || { echo "ERROR: Qt6Core.dll missing"; exit 1; }; \
    else \
        test -f /mxe/usr/${MXE_TARGETS}/qt6/lib/libQt6Core.a \
            || { echo "ERROR: libQt6Core.a missing"; exit 1; }; \
    fi && \
    # Copy the finished tree out of the cache mount (the mount itself is not part
    # of any image), without downloads, logs, leftover build dirs or ccache.
    mkdir -p /out && \
    tar -C / --exclude='mxe/pkg/*' --exclude='mxe/log/*' --exclude='mxe/tmp-*' \
        --exclude='mxe/.ccache' -cf - mxe | tar -C /out -xf -

# ---------------------------------------------------------------------------
FROM deps

# Qt Installer Framework (official builds, Qt 6 based): the Linux tools that run
# in the pipeline, and the Windows installerbase.exe that becomes the installer.
# installerbase.exe is already statically linked by Qt, so no static Qt build is
# needed for it. Layer comes before the MXE copy so it stays cached across MXE
# rebuilds. Stable paths: $IFW_BIN (on PATH) and $IFW_INSTALLERBASE.
ARG IFW_VERSION=4.7
ARG IFW_RUNTIME_LIBS="libxkbcommon-x11-0 libxkbcommon0 libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-render-util0 libxcb-xinerama0 libxcb-xkb1 libxcb-shape0 libxcb-randr0 libxcb-cursor0 libxcb-glx0 libx11-xcb1 libfontconfig1 libfreetype6 libgl1 libegl1 libdbus-1-3"
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends ${IFW_RUNTIME_LIBS} \
    && apt-get -qq clean && rm -rf /var/lib/apt/lists/* \
    && python3 -m venv /opt/aqt && /opt/aqt/bin/pip install --no-cache-dir aqtinstall \
    && IFW_PKG="qt.tools.ifw.$(echo "${IFW_VERSION}" | tr -d .)" \
    && /opt/aqt/bin/aqt install-tool linux   desktop tools_ifw "${IFW_PKG}" --outputdir /opt/qt \
    && /opt/aqt/bin/aqt install-tool windows desktop tools_ifw "${IFW_PKG}" --outputdir /opt/qt-win \
    && lin_bin=$(dirname "$(find /opt/qt/Tools/QtInstallerFramework -type f -name binarycreator | head -n1)") \
    && win_base=$(find /opt/qt-win/Tools/QtInstallerFramework -type f -name installerbase.exe | head -n1) \
    && { [ -x "${lin_bin}/binarycreator" ] || { echo "ERROR: Linux binarycreator not installed"; exit 1; }; } \
    && { [ -f "${win_base}" ] || { echo "ERROR: Windows installerbase.exe not installed"; exit 1; }; } \
    && { ! ldd "${lin_bin}/binarycreator" | grep 'not found' || { echo "ERROR: binarycreator misses runtime libraries"; exit 1; }; } \
    && mkdir -p /opt/ifw && ln -s "${lin_bin}" /opt/ifw/bin && ln -s "${win_base}" /opt/ifw/installerbase.exe \
    && rm -rf /opt/aqt
ENV IFW_BIN=/opt/ifw/bin
ENV IFW_INSTALLERBASE=/opt/ifw/installerbase.exe

ARG MXE_LINK=shared
ENV MXE_TARGETS="x86_64-w64-mingw32.${MXE_LINK}"
ENV PATH=/mxe/usr/bin:/opt/ifw/bin:$PATH

COPY --from=builder /out/mxe /mxe
