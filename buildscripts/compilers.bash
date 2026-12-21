#!/usr/bin/env bash

# compilers.bash: Common logic for compiling SST, specifically setting up
# compiler environment variables.
#
# Note: some variables appear unused because this file is sourced, not
# executed, in order to avoid polluting the environment.

set -eo pipefail

# Use ccache if present on the PATH.  There are two primary ways to specify
# the use of ccache:
#
# 1. Symlink gcc/clang/g++/clang++/... to `ccache` and place the directory
# containing symlinks early on in the PATH.  Do not set CC/CXX/... explicitly
# and instead let the build system search for compilers.
#
# 2. Prefix gcc/clang/g++/clang++/... calls with ccache, so `ccache gcc` etc.
#
# Because we use CC/CXX/... to control the compiler, and there are many
# different compilers we may want to use, the use of the environment variables
# is incompatible with symlinks, so we must use ccache in compiler launcher
# mode.
if command -v ccache >&/dev/null; then
    compiler_prefix="$(realpath "$(command -v ccache)") "
    export CCACHE_DEBUG=1
    CCACHE_DEBUGDIR="$(mktemp --directory ccache-debugdir.XXXXXXXXXX)"
    export CCACHE_DEBUGDIR
    CCACHE_LOGFILE="$(mktemp ccache-logfile.XXXXXXXXXX)"
    export CCACHE_LOGFILE
else
    compiler_prefix=""
fi

source "$(dirname "${BASH_SOURCE[0]}")"/python.bash

# Functions for the *_spack.sh scripts.  The compilers, MPI, and Python come
# from Spack.
#
# To use this, the desired compiler must be registered with Spack (shown under
# `spack compilers`).  However, it is not `spack load`ed into the environment,
# but only its CC and CXX paths exported.
source_compilers_nompi() {
    local spack_compiler_spec="${1}"

    SCRIPTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    local compiler_paths
    compiler_paths="$(spack python "${SCRIPTDIR}"/spack_get_compilers.py --spec "${spack_compiler_spec}")"
    CC="${compiler_prefix}$(echo "${compiler_paths}" | jq -r .c)"
    CXX="${compiler_prefix}$(echo "${compiler_paths}" | jq -r .cxx)"

    if [[ -n "${CLANG_LIBCXX}" ]]; then
        export CXXFLAGS="-stdlib=libc++"
    fi

    export CC
    export CXX
}

source_compilers_mpi() {
    local spack_compiler_spec="${1}"

    source_compilers_nompi "${spack_compiler_spec}"

    local ompi_version="4.1.8"
    local ompi_loc
    # shellcheck disable=SC2086
    ompi_loc="$(spack location -i openmpi@${ompi_version} %c,cxx=${spack_compiler_spec})"
    export MPICC="${compiler_prefix}${ompi_loc}"/bin/mpicc
    export MPICXX="${compiler_prefix}${ompi_loc}"/bin/mpicxx
    export CPPFLAGS="-I${ompi_loc}/include"
}

# Functions for the *_nodeps*.sh scripts.  These do not use Spack.  The
# compilers and MPI come from the environment or the PATH, and Python comes
# from uv.

# Print the value of one macro from the output of `cc -dM -E`.
macro_value() {
    local macros="${1}"
    local name="${2}"
    awk -v name="${name}" '$1 == "#define" && $2 == name { print $3 }' <<< "${macros}"
}

# Print a Spack-style spec for a compiler, such as gcc@13.2.0.  The vendor
# and version come from the predefined macros, because the text of
# `--version` is different for each vendor and each distribution.
compiler_spec() {
    local compiler="${1}"
    local language="${2}"
    local macros
    macros="$("${compiler}" -dM -E -x "${language}" - < /dev/null)"

    local intel
    intel="$(macro_value "${macros}" __INTEL_LLVM_COMPILER)"
    if [[ -n "${intel}" ]]; then
        # YYYYMMPP, for example 20250100 for 2025.1.0
        echo "oneapi@${intel:0:4}.$((10#${intel:4:2})).$((10#${intel:6:2}))"
        return
    fi

    local name
    local prefix
    if [[ -n "$(macro_value "${macros}" __apple_build_version__)" ]]; then
        name=apple-clang
        prefix=__clang
    elif [[ -n "$(macro_value "${macros}" __clang__)" ]]; then
        name=clang
        prefix=__clang
    elif [[ -n "$(macro_value "${macros}" __GNUC__)" ]]; then
        name=gcc
        prefix=__GNUC
    else
        echo "Unknown compiler: ${compiler}" >&2
        return 1
    fi

    local major minor patch
    if [[ "${prefix}" == __GNUC ]]; then
        major="$(macro_value "${macros}" __GNUC__)"
        minor="$(macro_value "${macros}" __GNUC_MINOR__)"
        patch="$(macro_value "${macros}" __GNUC_PATCHLEVEL__)"
    else
        major="$(macro_value "${macros}" __clang_major__)"
        minor="$(macro_value "${macros}" __clang_minor__)"
        patch="$(macro_value "${macros}" __clang_patchlevel__)"
    fi
    echo "${name}@${major}.${minor}.${patch}"
}

# Set CC and CXX from CC and CXX, or else from gcc and g++ on the PATH.  Each
# must be one command, without ccache: ccache is added here.
#
# Set toolchain to the argument if there is one.  Otherwise, set it to the
# spec of the compilers, for example gcc@13.2.0.  Use the argument for a
# variant that the compiler macros do not show, for example clang-libcxx.
source_compilers_path_nompi() {
    local toolchain_override="${1:-}"

    local cc
    local cxx
    if ! cc="$(command -v "${CC:-gcc}")"; then
        echo "C compiler not found: ${CC:-gcc}" >&2
        exit 1
    fi
    if ! cxx="$(command -v "${CXX:-g++}")"; then
        echo "C++ compiler not found: ${CXX:-g++}" >&2
        exit 1
    fi

    local cc_spec
    local cxx_spec
    cc_spec="$(compiler_spec "${cc}" c)"
    cxx_spec="$(compiler_spec "${cxx}" c++)"
    if [[ "${cc_spec}" != "${cxx_spec}" ]]; then
        echo "The C compiler ${cc} (${cc_spec}) and the C++ compiler ${cxx} (${cxx_spec}) are different" >&2
        exit 1
    fi

    # shellcheck disable=SC2034  # used by the scripts that source this file
    toolchain="${toolchain_override:-${cc_spec}}"

    CC="${compiler_prefix}${cc}"
    CXX="${compiler_prefix}${cxx}"

    if [[ -n "${CLANG_LIBCXX}" ]]; then
        export CXXFLAGS="-stdlib=libc++"
    fi

    export CC
    export CXX
}

# Also set MPICC and MPICXX from MPICC and MPICXX, or else from mpicc and
# mpicxx on the PATH.  The MPI wrappers are told to use CC and CXX, so the
# toolchain is the same for all of them.
source_compilers_path_mpi() {
    local cc="${CC:-gcc}"
    local cxx="${CXX:-g++}"

    source_compilers_path_nompi "${1:-}"

    local mpicc
    local mpicxx
    if ! mpicc="$(command -v "${MPICC:-mpicc}")"; then
        echo "MPI C compiler not found: ${MPICC:-mpicc}" >&2
        exit 1
    fi
    if ! mpicxx="$(command -v "${MPICXX:-mpicxx}")"; then
        echo "MPI C++ compiler not found: ${MPICXX:-mpicxx}" >&2
        exit 1
    fi

    # Open MPI and MPICH wrappers
    OMPI_CC="$(command -v "${cc}")"
    OMPI_CXX="$(command -v "${cxx}")"
    export OMPI_CC OMPI_CXX
    export MPICH_CC="${OMPI_CC}"
    export MPICH_CXX="${OMPI_CXX}"

    export MPICC="${compiler_prefix}${mpicc}"
    export MPICXX="${compiler_prefix}${mpicxx}"

    # Only Open MPI has --showme.  For other MPI implementations, the
    # wrappers give the include directory.
    local incdirs
    if incdirs="$("${mpicc}" --showme:incdirs 2> /dev/null)"; then
        local dirs
        read -r -a dirs <<< "${incdirs}"
        local dir
        for dir in "${dirs[@]}"; do
            CPPFLAGS="${CPPFLAGS:+${CPPFLAGS} }-I${dir}"
        done
        export CPPFLAGS
    fi
}

# delete '@' and '=' characters if present
clean_suffix() {
    local suffix="${1}"
    local tmp="${suffix//@/}"
    local cleaned="${tmp//=/}"
    echo "${cleaned}"
}

# Handle the case where the Pin binary is on the path but the SST-specific
# environment variable needed for the compile and link lines isn't present.
if [[ -z "${INTEL_PIN_DIRECTORY}" ]]; then
    pinloc="$(command -v pin || true)"
    if [[ -n "${pinloc}" ]]; then
        INTEL_PIN_DIRECTORY="$(dirname "$(dirname "${pinloc}")")"
        export INTEL_PIN_DIRECTORY
    fi
fi

if [ -n "${CUDA_INSTALL_PATH}" ]; then
    CUDA_TEXT="--with-cuda=${CUDA_INSTALL_PATH}"
elif [ -n "${CUDA_HOME}" ]; then
    export CUDA_INSTALL_PATH="${CUDA_HOME}"
    CUDA_TEXT="--with-cuda=${CUDA_INSTALL_PATH}"
else
    # shellcheck disable=SC2034
    CUDA_TEXT=""
fi

if [ -n "${GPGPUSIM_ROOT}" ]; then
    GPGPUSIM_TEXT="--with-gpgpusim=${GPGPUSIM_ROOT}"
else
    # shellcheck disable=SC2034
    GPGPUSIM_TEXT=""
fi

max_cpus() {
    local max=${1:-16}
    local cpu_count
    cpu_count="$(nproc)"

    if ((cpu_count > max)); then
        echo "${max}"
    else
        echo "${cpu_count}"
    fi
}

bear_make() {
    if command -v bear >&/dev/null; then
        "$(command -v bear)" -- make -j"$(max_cpus)"
    else
        make -j"$(max_cpus)"
    fi
}

bear_make_install() {
    bear_make
    make install -j"$(max_cpus)"
}
