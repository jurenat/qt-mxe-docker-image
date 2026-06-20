QT_VERSION ?= 6.12.1
BASE_TAG   ?= qt-base:latest
REGISTRY   ?= darkmoon32

# Single source of truth for module selection, passed to ALL images.
# "all" = every module (default); or e.g. QT_MODULES="qtmultimedia qtsvg".
QT_MODULES ?= all

# Same value, same arg name, every build -- no duplication.
MODARG = --build-arg QT_MODULES="$(QT_MODULES)"

WIN_IMAGE = qt-mxe-win

.PHONY: base linux windows windows-shared windows-static all push

base:
	docker build -t $(BASE_TAG) base

linux: base
	docker build --build-arg BASE_IMAGE=$(BASE_TAG) $(MODARG) -t qt-linux:$(QT_VERSION) linux

# Dynamically linked Qt: build the application.
windows-shared: base
	docker build --build-arg BASE_IMAGE=$(BASE_TAG) $(MODARG) --build-arg MXE_LINK=shared \
		-t $(WIN_IMAGE):$(QT_VERSION)-shared windows-mxe

# Statically linked Qt + Qt Installer Framework: pack the installer.
windows-static: base
	docker build --build-arg BASE_IMAGE=$(BASE_TAG) $(MODARG) --build-arg MXE_LINK=static \
		-t $(WIN_IMAGE):$(QT_VERSION)-static windows-mxe

windows: windows-shared windows-static

all: linux windows

# Publish only the self-contained child images; qt-base stays local.
push: all
	docker tag qt-linux:$(QT_VERSION) $(REGISTRY)/qt-linux:$(QT_VERSION)
	docker push $(REGISTRY)/qt-linux:$(QT_VERSION)
	for v in shared static; do \
		docker tag $(WIN_IMAGE):$(QT_VERSION)-$$v $(REGISTRY)/$(WIN_IMAGE):$(QT_VERSION)-$$v && \
		docker push $(REGISTRY)/$(WIN_IMAGE):$(QT_VERSION)-$$v || exit 1; \
	done
