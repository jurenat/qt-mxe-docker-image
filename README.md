# qt-mxe-docker-image

Docker images for Qt 6 development, split into a shared base plus purpose-built
children so each toolchain builds and ships independently:

| Image         | Built from         | Purpose                                           |
| ------------- | ------------------ | ------------------------------------------------- |
| `qt-base`     | `base/`            | Shared Ubuntu 26.04 layer (apt upgrade + tooling) |
| `qt-linux`    | `linux/`           | Native Linux Qt via **aqtinstall** (prebuilt)     |
| `qt-mxe-win:<ver>-shared` | `windows-mxe/` | Windows Qt as DLLs via **MXE** + Qt Installer Framework |
| `qt-mxe-win:<ver>-static` | `windows-mxe/` | Windows static Qt via **MXE** (single exe) + Qt Installer Framework |

The Linux image installs Qt's **prebuilt official binaries** (fast, but stock Qt
only — no custom `configure` flags). The Windows image builds Qt from source with
MXE, since there is no binary-install alternative for it.

## Building

The children are built `FROM` the local `qt-base` image, so the base must exist
first. The `Makefile` handles the ordering:

```bash
make all             # builds qt-base, then qt-linux and both qt-mxe-win variants
make linux           # qt-base + qt-linux only
make windows         # qt-base + qt-mxe-win:<ver>-shared and -static
make windows-shared  # qt-base + qt-mxe-win:<ver>-shared only
make windows-static  # qt-base + qt-mxe-win:<ver>-static only
```

Or build by hand (base first):

```bash
docker build -t qt-base base
docker build --build-arg BASE_IMAGE=qt-base:latest -t qt-linux:6.12.1 linux
docker build --build-arg BASE_IMAGE=qt-base:latest --build-arg MXE_LINK=shared -t qt-mxe-win:6.12.1-shared windows-mxe
docker build --build-arg BASE_IMAGE=qt-base:latest --build-arg MXE_LINK=static -t qt-mxe-win:6.12.1-static windows-mxe
```

## Selecting Qt modules

A single `QT_MODULES` variable controls module selection for **both** images — it
is defined once and passed to each build, so there is no per-image duplication.
It takes space-separated Qt module names; each image maps them to its own
toolchain (aqtinstall `-m <names>`, MXE `qt6-<name>`):

```bash
make all QT_MODULES="all"                    # every module (default)
make all QT_MODULES="qtmultimedia qtsvg"     # narrow both images to these
make all QT_MODULES=""                        # base Qt only
```

Discover valid module names for the Linux (aqtinstall) image with:

```bash
aqt list-qt linux desktop --modules 6.12.1 linux_gcc_64
```

### QtCoap

QtCoap is **not** shipped in Qt's prebuilt binaries, so the `qt-linux` image builds
it from source (`github.com/qt/qtcoap` at the tag matching `QT_VERSION`) and installs
it into the Qt prefix whenever `QT_MODULES` is `all` or includes `qtcoap`. The
`qt-mxe-win` image already provides it through MXE's `qt6-qtcoap` package, so both
images behave consistently — request `qtcoap` (or `all`) and you get `Qt6::Coap`.

### Per-image extras

- **Linux** — `QT_VERSION`, `QT_ARCH` (default `linux_gcc_64`; confirm with
  `aqt list-qt linux desktop --arch <version>`), `INSTALL_DIR` (default `/opt/Qt`),
  and the `QT_COMMON` / `QT_WEBENGINE` / `QT_MULTIMEDIA` / `QT_GRPC` system-library
  groups (override any to `""` to slim the image).
- **Windows** — `MXE_QT_PKGS` overrides the derived MXE package list entirely, for
  the cases where MXE's package names diverge from the `qt6-<name>` convention or a
  module has no MXE package (e.g. `qtwebengine`).

## Windows images

Both Windows images come from `windows-mxe/` and build Qt with MXE. `MXE_LINK`
selects the variant:

| `MXE_LINK` | Tag suffix | MXE target                   | Use it to build                             |
| ---------- | ---------- | ---------------------------- | ------------------------------------------- |
| `shared`   | `-shared`  | `x86_64-w64-mingw32.shared`  | an app linked against the Qt DLLs           |
| `static`   | `-static`  | `x86_64-w64-mingw32.static`  | a single self-contained executable          |

`MXE_TARGETS` in each image is set to its target. The build fails if the
expected Qt library (`Qt6Core.dll` / `libQt6Core.a`) is missing.

### MXE source

`MXE_REPO` / `MXE_BRANCH` default to the `qt6-qtgrpc-generators` branch of
`github.com/jurenat/mxe`: upstream MXE master (Qt 6.12.1, GCC 15) plus host
Qt gRPC/Protobuf code generators (`qt_add_protobuf` / `qt_add_grpc`) and
protobuf 21.12. Once those land upstream, switch with
`--build-arg MXE_REPO=https://github.com/mxe/mxe.git --build-arg MXE_BRANCH=master`.

### Qt Installer Framework

Both images ship Qt's official Installer Framework builds (`IFW_VERSION`,
default `4.7`, installed with aqtinstall):

- Linux tools `binarycreator`, `repogen`, `archivegen` in `$IFW_BIN` (on `PATH`);
  full install under `/opt/qt/Tools/QtInstallerFramework`.
- The Windows installer stub `$IFW_INSTALLERBASE`; full install under
  `/opt/qt-win/Tools/QtInstallerFramework`.

`installerbase.exe` must be self-contained, and Qt already ships it statically
linked, so packing an installer does **not** need the static image. The
installer payload is whatever you build: your app plus its Qt DLLs (shared) or
just the single exe (static).

```dockerfile
FROM darkmoon32/qt-mxe-win:6.12.1-shared AS build
COPY . /src
RUN x86_64-w64-mingw32.shared-cmake -S /src -B /build -G Ninja \
 && cmake --build /build && cmake --install /build --prefix /out
# ...also copy the needed Qt DLLs/plugins from /mxe/usr/x86_64-w64-mingw32.shared/qt6

FROM build AS installer
COPY installer/ /installer
RUN cp -a /out/. /installer/packages/com.example.app/data/ \
 && binarycreator -c /installer/config/config.xml -p /installer/packages \
      -t "$IFW_INSTALLERBASE" /setup.exe
```

### Resuming a failed Windows build

The MXE build runs inside a BuildKit cache mount (`id=mxe-<MXE_BRANCH>-<MXE_LINK>`)
that survives a failed `docker build`. Fix the cause and run the same command
again: MXE skips every package that is already installed and continues from the
one that failed. If a package fails, the tail of its MXE log is printed in the
build output.

- Do **not** pass `--no-cache` when resuming — it also discards the cache mount.
- `docker builder prune` (or BuildKit garbage collection when disk runs low)
  drops it too; the next build then starts from scratch.
- The shared and static variants use separate caches, so they can be built in
  parallel and never mix their MXE trees.
- To look around inside a failed build, use
  `BUILDX_EXPERIMENTAL=1 docker buildx debug --on=error build ...`.

## Publishing

Only `qt-linux` and the two `qt-mxe-win` tags are pushed to Docker Hub. `qt-base` is a
build-time-only dependency: its layers are baked into each child, so the published
images are self-contained and consumers never reference `qt-base`. Layers are
content-addressed, so the base layers shared by both children are stored/pulled
once regardless.

```bash
make push REGISTRY=docker.io/<user>
```

**CI note:** wherever the children are built, run `make base` first in the same job
— `qt-base` is not on Docker Hub to pull. Optionally push it to a *private*
registry as a build cache only.
