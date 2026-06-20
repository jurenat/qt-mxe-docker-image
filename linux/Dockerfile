ARG BASE_IMAGE=qt-base:latest
FROM ${BASE_IMAGE}

# Linux Qt image. Uses aqtinstall to fetch Qt's prebuilt official binaries
# (hours -> minutes) instead of compiling from source. This means stock Qt only:
# module selection is limited to officially shipped modules and there is no
# control over configure/compile flags. Need patched/custom Qt? Use a source build.

ARG QT_VERSION=6.12.1
ARG QT_HOST=linux
ARG QT_TARGET=desktop
ARG QT_ARCH=linux_gcc_64           # confirm via: aqt list-qt linux desktop --arch ${QT_VERSION}
ARG QT_MODULES=""                  # SHARED arg, passed by the Makefile; space-separated module names.
                                   #   "all" = every official module; "" = base Qt only.
ARG INSTALL_DIR=/opt/Qt

# Native toolchain. This image is meant for building in CI pipelines, so a
# compiler + CMake + Ninja are installed permanently (also used to build QtCoap
# below, which is not shipped in Qt's prebuilt binaries).
ARG QT_BUILD_TOOLS="build-essential cmake"

# System libraries required to USE the prebuilt Qt (link/run).
ARG QT_COMMON="libfontconfig1-dev libfreetype6-dev libx11-dev libxext-dev libxfixes-dev libxi-dev libxrender-dev libxcb1-dev libx11-xcb-dev libxcb-glx0-dev libxkbcommon-x11-dev libxcb-xfixes0-dev"
ARG QT_WEBENGINE="libssl-dev libxcursor-dev libxcomposite-dev libxdamage-dev libxrandr-dev libdbus-1-dev libcap-dev libxtst-dev libpulse-dev libudev-dev libpci-dev libnss3-dev libasound2-dev libxss-dev libegl1-mesa-dev"
ARG QT_MULTIMEDIA="libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev"
ARG QT_GRPC="libprotobuf-dev protobuf-compiler libgrpc++-dev libabsl-dev"

RUN apt update && apt install --no-install-recommends -y \
      ${QT_BUILD_TOOLS} \
      ${QT_COMMON} ${QT_WEBENGINE} ${QT_MULTIMEDIA} ${QT_GRPC} \
    && apt-get -qq clean && rm -rf /var/lib/apt/lists/*

# aqtinstall in an isolated venv (Ubuntu 26.04 is PEP-668 externally-managed).
RUN python3 -m venv /opt/aqt && /opt/aqt/bin/pip install --no-cache-dir aqtinstall
ENV PATH=/opt/aqt/bin:$PATH

# Prebuilt Qt + optional modules. `${QT_MODULES:+-m ${QT_MODULES}}` adds `-m ...`
# only when a list is given; `-m all` (QT_MODULES=all) installs every module.
#
# Cleanup runs in the SAME layer so the files never persist in the image:
#   - *.debug: separated gdb symbols, unused for compile/link (this is a CI image).
#   - large *.a not consumed when building against shared Qt: bundled third-party
#     (PhysX/Embree/ResonanceAudio/OpenXR) and QML-tooling backends (the
#     qmlls/qmldom/qmlformat binaries are already shipped and are kept).
# Do NOT blanket-delete *.a — link-time helpers (libQt6EntryPoint.a, plugin
# import libs) must remain, so only the explicit names below are removed.
RUN aqt install-qt ${QT_HOST} ${QT_TARGET} ${QT_VERSION} ${QT_ARCH} \
      ${QT_MODULES:+-m ${QT_MODULES}} -O ${INSTALL_DIR} \
    && find ${INSTALL_DIR} -name '*.debug' -delete \
    && find ${INSTALL_DIR} -type f \( \
         -name 'libQt6Bundled*.a' \
         -o -name 'libQt6QmlLS.a' \
         -o -name 'libQt6QmlDom.a' \
         -o -name 'libQt6LanguageServer.a' \
         -o -name 'libQt6QmlCompiler.a' \
       \) -delete

# Qt Installer Framework as a prebuilt tool (replaces the old from-source build).
RUN aqt install-tool ${QT_HOST} ${QT_TARGET} tools_ifw -O ${INSTALL_DIR}

# QtCoap is NOT in Qt's prebuilt binaries, so build it from source when requested
# (QT_MODULES = "all" or contains "qtcoap"), matching the installed Qt version
# exactly (tag v${QT_VERSION}) and installing into the Qt prefix.
RUN mods=" $(echo "${QT_MODULES}" | tr ',' ' ') "; \
    case "$mods" in \
      *" all "*|*" qtcoap "*) \
        echo "==> Building QtCoap v${QT_VERSION} from source" && \
        git clone --depth 1 -b v${QT_VERSION} https://github.com/qt/qtcoap.git /tmp/qtcoap && \
        ${INSTALL_DIR}/${QT_VERSION}/gcc_64/bin/qt-cmake -G Ninja -S /tmp/qtcoap -B /tmp/qtcoap/build \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX=${INSTALL_DIR}/${QT_VERSION}/gcc_64 && \
        cmake --build /tmp/qtcoap/build --parallel && \
        cmake --install /tmp/qtcoap/build && \
        test -f ${INSTALL_DIR}/${QT_VERSION}/gcc_64/lib/libQt6Coap.so \
            || { echo "ERROR: QtCoap build did not produce libQt6Coap.so"; exit 1; } && \
        rm -rf /tmp/qtcoap ;; \
      *) echo "==> QtCoap not requested; skipping" ;; \
    esac

ENV PATH=${INSTALL_DIR}/${QT_VERSION}/gcc_64/bin:$PATH
