# Image for the BOLT --branch-hint project. It packages prebuilt binaries:
#   /opt/bolt/new/bin    llvm-bolt, perf2bolt, merge-fdata with the patch
#   /opt/bolt/base/bin   llvm-bolt built from the unmodified base commit
#   /opt/bolt/tools      the LLVM tools that the regression test needs
#   /opt/bolt-hint       patch, workloads, scripts, results (this repository)
# docker/build_image.sh assembles the build context; scripts/build_bolt.sh
# shows how the binaries were built.
ARG BASE=ubuntu:24.04
FROM ${BASE}
ARG APT_MIRROR=
ENV DEBIAN_FRONTEND=noninteractive
# gcc, libc6-dev and binutils give the workload clang a linker and C runtime.
# perf comes from linux-tools; its wrapper script insists on a package for the
# running kernel, so link the real binary into PATH.
RUN if [ -n "$APT_MIRROR" ]; then \
      sed -i "s|http://archive.ubuntu.com|$APT_MIRROR|g; s|http://security.ubuntu.com|$APT_MIRROR|g" \
        /etc/apt/sources.list.d/ubuntu.sources; \
    fi && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      python3 gcc libc6-dev binutils util-linux linux-tools-generic && \
    ln -s "$(ls /usr/lib/linux-tools-*/perf | head -1)" /usr/local/bin/perf && \
    rm -rf /var/lib/apt/lists/*
COPY bolt /opt/bolt
COPY bolt-hint /opt/bolt-hint
WORKDIR /opt/bolt-hint
CMD ["./reproduce.sh", "quick"]
