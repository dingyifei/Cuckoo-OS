# The firmware toolchain image (Docker Compose under OrbStack: compose.yaml; run commands in it with run.sh).
# Every input is pinned, and the pins live in build-inputs.json "toolchainImage", not here: run.sh passes them as build
# arguments (tools/toolchain_check.py spec), so this file has no defaults. The base image is pinned by digest, the
# Debian packages by a dated snapshot, the LLVM source by SHA-256 (llvm-sources.json; the upstream signature is not
# checked). LLVM is built with the vendor string "Homebrew", so `clang --version` and `ld.lld --version` print the same
# first lines as the Homebrew builds the released ZIPs were made with (build-inputs.json "toolchain", hashed into the
# build identity). Only the ARM target is built; the targets built do not change ARM code generation.
# /opt/llvm/toolchain.json records the arguments the image was built with; toolchain_check.py verify compares it with
# the pin before every run. Building the image is the only step that needs the network.
ARG BASE

FROM ${BASE} AS snapshot
ARG SNAPSHOT
RUN rm -f /etc/apt/sources.list.d/* /etc/apt/sources.list && \
    printf 'Types: deb\nURIs: http://snapshot.debian.org/archive/debian/%s\nSuites: trixie trixie-updates\nComponents: main\nCheck-Valid-Until: no\n\nTypes: deb\nURIs: http://snapshot.debian.org/archive/debian-security/%s\nSuites: trixie-security\nComponents: main\nCheck-Valid-Until: no\n' "$SNAPSHOT" "$SNAPSHOT" > /etc/apt/sources.list.d/snapshot.sources && \
    printf 'Acquire::Retries "5";\n' > /etc/apt/apt.conf.d/80retries

FROM snapshot AS llvm
ARG LLVM_VERSION
ARG LLVM_SHA256
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl xz-utils cmake ninja-build python3 g++ && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL -o /tmp/llvm.tar.xz "https://github.com/llvm/llvm-project/releases/download/llvmorg-${LLVM_VERSION}/llvm-project-${LLVM_VERSION}.src.tar.xz" && \
    echo "${LLVM_SHA256}  /tmp/llvm.tar.xz" | sha256sum -c - && \
    mkdir /src && tar -xJf /tmp/llvm.tar.xz -C /src --strip-components=1 && rm /tmp/llvm.tar.xz
RUN cmake -G Ninja -S /src/llvm -B /build \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/llvm \
      -DLLVM_ENABLE_PROJECTS="clang;lld" -DLLVM_TARGETS_TO_BUILD=ARM \
      -DCLANG_VENDOR=Homebrew -DLLD_VENDOR=Homebrew \
      -DLLVM_ENABLE_ASSERTIONS=OFF -DLLVM_APPEND_VC_REV=OFF \
      -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF \
      -DCLANG_INCLUDE_TESTS=OFF -DCLANG_INCLUDE_DOCS=OFF \
      -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_TERMINFO=OFF \
      -DLLVM_PARALLEL_LINK_JOBS=2 && \
    ninja -C /build install-clang install-clang-resource-headers install-lld install-llvm-nm install-llvm-objcopy && \
    rm -rf /build /src

FROM snapshot
RUN apt-get update && apt-get install -y --no-install-recommends python3 && rm -rf /var/lib/apt/lists/*
COPY --from=llvm /opt/llvm /opt/llvm
ENV PATH=/opt/llvm/bin:$PATH
ARG BASE
ARG SNAPSHOT
ARG LLVM_VERSION
ARG LLVM_SHA256
ARG RECIPE_SHA256
RUN for v in "$BASE" "$SNAPSHOT" "$LLVM_VERSION" "$LLVM_SHA256" "$RECIPE_SHA256"; do [ -n "$v" ] || { echo 'a build argument is empty; build through run.sh' >&2; exit 1; }; done && \
    printf '{"base":"%s","snapshot":"%s","llvmVersion":"%s","llvmSha256":"%s","recipeSha256":"%s"}\n' \
      "$BASE" "$SNAPSHOT" "$LLVM_VERSION" "$LLVM_SHA256" "$RECIPE_SHA256" > /opt/llvm/toolchain.json
