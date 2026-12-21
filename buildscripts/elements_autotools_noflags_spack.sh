#!/usr/bin/env bash

# shellcheck disable=SC2086
# https://web.archive.org/web/20230401201759/https://wiki.bash-hackers.org/scripting/debuggingtips#making_xtrace_more_useful
export PS4='+(${BASH_SOURCE}:${LINENO}): ${FUNCNAME[0]:+${FUNCNAME[0]}(): }'
set -x

set -eo pipefail

SCRIPTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPTDIR}"/compilers.bash
source "${SCRIPTDIR}"/spack_deps_elements.sh

toolchain="${1}"

source_compilers_mpi "${toolchain}"
source_python_spack

suffix="$(clean_suffix autotools_noflags_spack_${toolchain})"

dir_src="${PWD}"/sst-elements
dir_build="${PWD}"/sst-elements-build-${suffix}
dir_core="${PWD}"/install_${suffix}
dir_install="${dir_core}"

\rm -rf "${dir_build}" || true
# \rm -rf "${dir_install}" || true

pushd "${dir_src}"
git clean -Xdf .
./autogen.sh
popd

mkdir -p "${dir_build}"
pushd "${dir_build}"

# doesn't compile at all?
# --with-dumpi="$(spack location -i sst-dumpi)" \

# problem with env view
# --with-hybridsim="$(spack location -i hybridsim)" \

# removed
# --with-nvdimmsim="$(spack location -i nvdimmsim)" \

# problem with SST integration
# --with-otf="$(spack location -i otf)" \

# ???
# --with-dramsim3="$(spack location -i dramsim3)" \

# TODO remove dependence on INTEL_PIN_DIRECTORY and only depend on spack
# commands; in the meantime, you need to do `export
# INTEL_PIN_DIRECTORY="$(spack location -i intel-pin)"` or the empty string if
# it's not available.
[ -n "${INTEL_PIN_DIRECTORY}" ] && PIN_TEXT="--with-pin=$(spack location -i intel-pin)" || PIN_TEXT="--without-pin"
INSTALL="$(command -v install) -p" "${dir_src}"/configure \
    --with-python="${python_config_loc}" \
    --prefix="${dir_install}" \
    --with-dramsim="$(spack location -i dramsim2)" \
    --with-goblin-hmcsim="$(spack location -i goblin-hmc-sim)" \
    --with-hbmdramsim="$(spack location -i hbm-dramsim2)" \
    --with-ramulator="$(spack location -i ramulator)" \
    --with-fdsim="$(spack location -i flashdimmsim)" \
    --with-otf2="$(spack location -i otf2)" \
    "${PIN_TEXT}" \
    --with-llvm="$(spack location -i llvm)" \
    --with-sst-core="${dir_core}"

bear_make_install
ln -fsv "${dir_build}"/compile_commands.json "${dir_src}"/compile_commands.json
# To run, you *must* do `spack load hdf5`, otherwise the rpath for HDF5 in
# sstsim.x won't be set properly.
