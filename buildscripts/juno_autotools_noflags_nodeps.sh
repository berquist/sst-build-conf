#!/usr/bin/env bash

# juno_autotools_noflags_nodeps.sh: Compile and install juno, using the
# Autotools build system, without explicitly specifying any additional build
# dependencies at configure time.

# shellcheck disable=SC2086
# https://web.archive.org/web/20230401201759/https://wiki.bash-hackers.org/scripting/debuggingtips#making_xtrace_more_useful
export PS4='+(${BASH_SOURCE}:${LINENO}): ${FUNCNAME[0]:+${FUNCNAME[0]}(): }'
set -x

set -eo pipefail

SCRIPTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPTDIR}"/compilers.bash

source_compilers_path_mpi "${1:-}"

suffix="$(clean_suffix autotools_noflags_nodeps_${toolchain})"

dir_src="${PWD}"/juno
# dir_build="${PWD}"/juno-build-${suffix}
dir_install="${PWD}"/install_${suffix}

# \rm -rf "${dir_build}" || true
# \rm -rf "${dir_install}" || true

pushd "${dir_src}"
git clean -Xdf .
# popd

# mkdir -p "${dir_build}"
# pushd "${dir_build}"

# TODO errors in subshells aren't propagated

pushd asm
(
    # shellcheck source=/dev/null  # written by the core build
    source "${dir_install}/bin/sst-env.sh"
    bear_make
)
popd

pushd src
(
    # shellcheck source=/dev/null  # written by the core build
    source "${dir_install}/bin/sst-env.sh"
    bear_make
    # Unlike the other build scripts, run the tests because they're so cheap.
    sst-test-elements -w '*juno*'
)
popd
