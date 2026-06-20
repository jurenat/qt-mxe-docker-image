FROM ubuntu:26.04

# Shared base image for the qt-linux and qt-mxe-win builds. It only carries the
# expensive `apt full-upgrade` plus tooling both children need; image-specific
# toolchains (compilers, MXE packages, Qt runtime libs) live in the children.
ENV DEBIAN_FRONTEND=noninteractive

ARG BASE_TOOLS="git wget ca-certificates xz-utils locales ninja-build python3 python3-pip python3-venv"

RUN apt update && apt full-upgrade -y && apt-get autoremove -y \
    && apt install --no-install-recommends -y ${BASE_TOOLS} \
    && locale-gen en_US.UTF-8 \
    && apt-get -qq clean && rm -rf /var/lib/apt/lists/*
