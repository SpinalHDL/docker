# SpinalHDL docker image

This is the SpinalHDL docker image which could be a base of a custom image.

The image includes the sbt launcher, so it does not need to be downloaded at
runtime. On the all-in-one image, sbt and project dependencies may still
require network access on first run; the variant images below pre-bake both.

## Image variants

Published at `ghcr.io/readon/spinalhdl-docker` (public). Each release tag
publishes two **variant** images. The legacy all-in-one line (v1.4.x, tag
`:master`) is frozen: this repo no longer builds or pushes it, and the
existing `:master` image stays in the registry for current users.

| tag | Scala | Verilator | pre-baked cache |
|---|---|---|---|
| `v1.5.0-scala-2.12` | 2.12.18 | v4.228 | sbt 1.10.0 boot + SpinalHDL dependency cache (see below) |
| `v1.5.0-scala-2.13` | 2.13.12 | v5.036 | sbt 1.10.0 boot + SpinalHDL dependency cache (see below) |
| `:master` (all-in-one, legacy, frozen) | — | v5.036 | none — first sbt run downloads launcher + dependencies |

The only differences between a variant and the legacy all-in-one are the
Verilator version and the prewarm layer; the toolchain is otherwise identical.

## Toolchain

All images share the same toolchain (Ubuntu 22.04, OpenJDK 17):

- sbt launcher 1.11.2 (`/opt/bin/sbt`)
- mill 1.1.0
- Verilator (version per image, see table above)
- yosys 0.41, SymbiYosys (sby) yosys-0.41
- what4-solvers `snapshot-20221212` (yices, z3, cvc4, cvc5)
- Boolector 3.2.2 (+ lingeling, btor2tools)
- GHDL `f5b887f` + ghdl-yosys-plugin `0c4740a`
- Icarus Verilog (iverilog, apt)
- python3 + cocotb 1.8.1 (+ cocotb-test, click)

## Prewarm (variant images only)

Variant images are built from the `prewarm` stage (`FROM run AS prewarm`).
During the build they:

1. clone SpinalHDL at the pinned ref (`ARG SPINALHDL_REF=v1.15.0`, the
   upstream release tag at the time of the image) into `/sbt/spinalhdl`,
2. run `sbt ++$SCALA_VERSION update Test/update tester/scalaCompilerBridgeBinaryJar`,
   which downloads the sbt 1.10.0 launcher (SpinalHDL pins sbt 1.10.0 in
   `project/build.properties`; the launcher shipped in the image is only the
   bootstrap), resolves the dependency graph of all six modules (root `all`
   aggregate), and fetches the zinc compiler bridge (`scala2-sbt-bridge`) for
   `$SCALA_VERSION` — the artifact CI jobs would otherwise download cold at
   first compile (one leaf project is enough: the bridge is shared by all
   projects of the same Scala version),
3. warm the dev-branch meta-plugin delta: the fork's dev branch pins
   `sbt-pgp 2.1.2` / `sbt-sonatype 2.3` in `project/plugin.sbt` (different from
   the tag-baked versions), so a dummy project carrying exactly those plugins
   is warmed (`ARG DEV_SBT_PGP_VERSION` / `ARG DEV_SBT_SONATYPE_VERSION`) to
   keep CI from cold-downloading them and hitting Maven Central 429s — bump
   the two ARGs and rebuild if dev's `plugin.sbt` versions change,
4. remove the source tree, keeping only the caches under `/sbt`
   (`COURSIER_CACHE=/sbt/.cache/coursier/v1`, plus `/sbt/.sbt/boot`,
   `/sbt/.sbt`, `/sbt/.ivy2`; `SBT_OPTS` pins all of these) and a manifest
   at `/sbt/warm-info.txt` (ref, resolved commit, Scala version, date).

So a first sbt run on the **matching** Scala version of the **same**
SpinalHDL ref works offline. Building a different SpinalHDL version or a
different Scala version still needs network access for the delta.

## Usage

- Custom image: `FROM ghcr.io/readon/spinalhdl-docker:<tag>` (pick the variant
  matching the Scala version you build with).
- SpinalHDL CI: the `sbt-tests.yml` wrapper workflows pass the tag through
  their `docker_image_version` input (e.g. `v1.5.0-scala-2.12` for the 2.12
  streams, `v1.5.0-scala-2.13` for the 2.13 stream).

## Publishing

A single git tag (e.g. `v1.5.0`) is expanded by `.github/workflows/docker.yml`
into the two variant tags `<tag>-scala-2.12` and `<tag>-scala-2.13`; both
variants build in one job so they share layer caches. The legacy all-in-one
target is no longer built or pushed. What gets pushed depends on the trigger:

- tag push → publishes the two variant tags
- master push / pull request → builds the variants for verification only, publishes nothing
