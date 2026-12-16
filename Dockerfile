# Copyright 2023 by the SpinalHDL Docker contributors
# SPDX-License-Identifier: GPL-3.0-only
#
# Author(s): Pavel Benacek <pavel.benacek@gmail.com>
#            Leuenberger Niklaus <https://github.com/NikLeberg>

ARG UBUNTU_VERSION=22.04
FROM ubuntu:$UBUNTU_VERSION AS base

ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8 PATH="$PATH:/opt/bin"

ARG COURSIER_CACHE_DEFAULT="/sbt/.cache/coursier/v1"
ARG SBT_OPTS_DEFAULT="-Dsbt.override.build.repos=true -Dsbt.boot.directory=/sbt/.sbt/boot -Dsbt.global.base=/sbt/.sbt -Dsbt.ivy.home=/sbt/.ivy2 -Duser.home=/sbt -Dsbt.global.localcache=/sbt/.sbt/cache"
ENV COURSIER_CACHE=$COURSIER_CACHE_DEFAULT
ENV SBT_OPTS=$SBT_OPTS_DEFAULT

ARG DEPS_RUNTIME="ca-certificates gnupg2 openjdk-17-jdk-headless ccache curl g++ gcc git libtcl8.6 python3 python3-pip python3-pip-whl libpython3-dev ssh locales make libgnat-10 iverilog libboost1.74-dev"
RUN apt-get update && \
    apt-get install -y --no-install-recommends $DEPS_RUNTIME

FROM base AS build-symbiyosys

ENV PREFIX=/opt
ARG DEPS_YOSYS="autoconf build-essential clang cmake libffi-dev libreadline-dev pkg-config tcl-dev unzip flex bison gnat libz-dev"
RUN apt-get install -y --no-install-recommends $DEPS_YOSYS

ARG YOSYS_VERSION="yosys-0.41"
RUN git clone https://github.com/YosysHQ/yosys.git yosys && \
    cd yosys && \
    git checkout $YOSYS_VERSION && \
    make PREFIX=$PREFIX -j$(nproc) && \
    make PREFIX=$PREFIX install && \
    cd .. && \
    rm -Rf yosys

ARG SOLVERS_PATH="snapshot-20221212/ubuntu-22.04-bin.zip"
RUN mkdir solver && cd solver && \
    curl -o solvers.zip -sL "https://github.com/GaloisInc/what4-solvers/releases/download/${SOLVERS_PATH}" && \
    unzip solvers.zip && \
    rm solvers.zip && \
    chmod +x * && \
    cp cvc4 $PREFIX/bin/cvc4 && \
    cp cvc5 $PREFIX/bin/cvc5 && \
    cp z3 $PREFIX/bin/z3 && \
    cp yices $PREFIX/bin/yices && \
    cp yices-smt2 $PREFIX/bin/yices-smt2 && \
    cd .. && rm -rf solver

ARG BOOLECTOR_VERSION="3.2.2"
RUN curl -L "https://github.com/Boolector/boolector/archive/refs/tags/$BOOLECTOR_VERSION.tar.gz" \
      | tar -xz \
    && cd boolector-$BOOLECTOR_VERSION \
    && ./contrib/setup-lingeling.sh \
    && ./contrib/setup-btor2tools.sh \
    && ./configure.sh --prefix $PREFIX \
    && make PREFIX=$PREFIX -C build -j$(nproc) \
    && make PREFIX=$PREFIX -C build install \
    && cd .. \
    && rm -Rf boolector-$BOOLECTOR_VERSION

ARG SYMBIYOSYS_VERSION="yosys-0.41"
RUN git clone https://github.com/YosysHQ/sby.git SymbiYosys && \
    cd SymbiYosys && \
    git checkout $SYMBIYOSYS_VERSION && \
    make PREFIX=$PREFIX -j$(nproc) install && \
    cd .. && \
    rm -Rf SymbiYosys

ARG GHDL_VERSION="f5b887f"
RUN git clone https://github.com/ghdl/ghdl ghdl && \
    cd ghdl && \
    git checkout $GHDL_VERSION && \
    mkdir build && \
    cd build && \
    ../configure --prefix=$PREFIX && \
    make && \
    make install && \
    cd ../.. && \
    rm -Rf ghdl

ARG GHDL_PLUGIN_VERSION="0c4740a"
RUN git clone https://github.com/ghdl/ghdl-yosys-plugin.git ghdl-yosys-plugin && \
    cd ghdl-yosys-plugin && \
    git reset $GHDL_PLUGIN_VERSION --hard && \
    make YOSYS_PREFIX=$PREFIX install && \
    cd .. && \
    rm -Rf ghdl-yosys-plugin

FROM base AS build-verilator

ENV PREFIX=/opt
ARG DEPS_VERILATOR="perl make autoconf g++ flex bison ccache libgoogle-perftools-dev numactl perl-doc libfl2 libfl-dev zlib1g zlib1g-dev help2man"
RUN apt-get install -y --no-install-recommends $DEPS_VERILATOR

ARG VERILATOR_VERSION="v5.036"
RUN git clone https://github.com/verilator/verilator verilator && \
    cd verilator && \
    git checkout $VERILATOR_VERSION && \
    autoconf && \
    ./configure --prefix $PREFIX && \
    make PREFIX=$PREFIX -j$(nproc) && \
    make PREFIX=$PREFIX install && \
    cd ../.. && \
    rm -Rf verilator

FROM base AS build-spinal

# # Add repos and install sbt 
# RUN curl -sL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x2EE0EA64E40A89B84B2DF73499E82A75642AC823" \
#         | gpg2 --dearmour -o /usr/share/keyrings/sdb-keyring.gpg \
#     && echo "deb [arch=amd64 signed-by=/usr/share/keyrings/sdb-keyring.gpg] https://repo.scala-sbt.org/scalasbt/debian all main" \
#         | tee /etc/apt/sources.list.d/sbt.list \
#     && echo "deb [arch=amd64 signed-by=/usr/share/keyrings/sdb-keyring.gpg] https://repo.scala-sbt.org/scalasbt/debian /" \
#         | tee /etc/apt/sources.list.d/sbt_old.list \
#     && apt update && apt install sbt

ARG MILL_VERSION="1.1.0"
RUN \
  curl -L -o /usr/local/bin/mill https://repo1.maven.org/maven2/com/lihaoyi/mill-dist/$MILL_VERSION/mill-dist-$MILL_VERSION-mill.sh && \
  chmod +x /usr/local/bin/mill && \
  mkdir -p /tmp/mill-build && \
    cd /tmp/mill-build && \
    touch build.sc && \
    mill -i resolve _ && \
    cd / && \
    rm -rf /tmp/mill-build

FROM base AS run

RUN pip install cocotb==1.8.1 cocotb-test click && \
    pip cache purge

# Add repos and install sbt 
RUN curl -sL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x2EE0EA64E40A89B84B2DF73499E82A75642AC823" \
        | gpg2 --dearmour -o /usr/share/keyrings/sdb-keyring.gpg \
    && echo "deb [arch=amd64 signed-by=/usr/share/keyrings/sdb-keyring.gpg] https://repo.scala-sbt.org/scalasbt/debian all main" \
        | tee /etc/apt/sources.list.d/sbt.list \
    && echo "deb [arch=amd64 signed-by=/usr/share/keyrings/sdb-keyring.gpg] https://repo.scala-sbt.org/scalasbt/debian /" \
        | tee /etc/apt/sources.list.d/sbt_old.list \
    && apt update && apt install sbt && apt clean && rm -rf /var/lib/apt/lists/* /var/cache/debconf/* /var/log/* /tmp/*

RUN curl -fsSL --retry 3 \
      https://repo.maven.apache.org/maven2/org/scala-sbt/sbt-launch/1.11.2/sbt-launch-1.11.2.jar \
      -o /usr/share/sbt/bin/sbt-launch.jar && \
    echo "177a8017ad38e056942771b44334214e51c225e96149125f9b9568e6d116282c  /usr/share/sbt/bin/sbt-launch.jar" | sha256sum -c -

RUN --network=none sbt --script-version

RUN git config --system --add safe.directory '*'

COPY --from=build-symbiyosys /opt /opt
COPY --from=build-verilator /opt /opt
COPY --from=build-spinal /opt /opt
COPY --from=build-spinal /usr/local/bin/mill /opt/bin/mill
# COPY --from=build-spinal /sbt /sbt

# Variant prewarm: pre-bakes the /sbt cache (sbt 1.10.0 boot + SpinalHDL dependency
# graph + the zinc compiler bridge for $SCALA_VERSION, which CI jobs would
# otherwise fetch cold at first compile); legacy = --target run, variants =
# --target prewarm (see .github/workflows/docker.yml)
FROM run AS prewarm

ARG SPINALHDL_REF=v1.15.0
ARG SCALA_VERSION=2.12.18

RUN git clone https://github.com/SpinalHDL/SpinalHDL.git /sbt/spinalhdl && \
    cd /sbt/spinalhdl && \
    git checkout $SPINALHDL_REF && \
    git submodule update --init --recursive

RUN cd /sbt/spinalhdl && \
    sbt ++$SCALA_VERSION update Test/update tester/scalaCompilerBridgeBinaryJar && \
    { echo "ref=$SPINALHDL_REF"; git rev-parse HEAD; echo "scala=$SCALA_VERSION"; date -u; } > /sbt/warm-info.txt && \
    cp project/build.properties /sbt/dev-meta-build.properties && \
    rm -rf /sbt/spinalhdl

# Pre-warm the dev-branch meta-plugin delta: the fork's dev branch pins
# sbt-pgp 2.1.2 / sbt-sonatype 2.3 in project/plugin.sbt (different from the
# tag-baked versions), so a cold CI download hits Maven Central 429s; a dummy
# project resolves that closure into the same /sbt cache (bump the two ARGs
# below and rebuild when dev's plugin.sbt versions change)
ARG DEV_SBT_PGP_VERSION=2.1.2
ARG DEV_SBT_SONATYPE_VERSION=2.3

RUN mkdir -p /sbt/warmdev/project && \
    cd /sbt/warmdev && \
    cp /sbt/dev-meta-build.properties project/build.properties && \
    echo "ThisBuild / scalaVersion := \"$SCALA_VERSION\"" > build.sbt && \
    printf 'addSbtPlugin("com.github.sbt" %% "sbt-pgp" %% "%s")\naddSbtPlugin("org.xerial.sbt" %% "sbt-sonatype" %% "%s")\n' "$DEV_SBT_PGP_VERSION" "$DEV_SBT_SONATYPE_VERSION" > project/plugin.sbt && \
    sbt update

RUN rm -rf /sbt/warmdev /sbt/dev-meta-build.properties
