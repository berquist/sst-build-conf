# sst-build-conf
Scripts for configuring SST (core, elements) with different dependencies (Spack) and build systems (autotools, CMake)

## Dependencies

| Tool                                                                 | Needed by                                                                  |
| -------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| Bash                                                                 | All scripts                                                                |
| coreutils: `dirname`, `install`, `ln`, `mktemp`, `nproc`, `realpath` | All scripts                                                                |
| C and C++ compilers                                                  | All scripts                                                                |
| Git                                                                  | Scripts that run `git clean` on the checkout before the build              |
| Autoconf, Automake, Libtool, Make                                    | `*_autotools_*` scripts                                                    |
| CMake, Ninja                                                         | `*_cmake_*` scripts                                                        |
| Spack, jq                                                            | `*_spack.sh`: compilers, Open MPI, Python, and the optional dependencies   |
| awk                                                                  | `*_nodeps*.sh`: reads the compiler vendor and version                      |
| MPI: `mpicc`, `mpicxx`                                               | `*_nodeps*.sh` without `_nompi`                                            |
| uv                                                                   | `*_nodeps*.sh` that build with Python.  uv downloads Python 3.9 if needed. |
| ccache, Bear                                                         | Optional, all scripts: used if on the PATH.  The Spack envs include Bear.  |

The elements scripts build with Intel Pin if `INTEL_PIN_DIRECTORY` is set or
`pin` is on the PATH.

## Script families

Run the scripts from the directory that contains the `sst-core`,
`sst-elements`, and other checkouts.  The build and install directories go
there too.

| Family         | Compilers and MPI                                | Python and its packages                               |
| -------------- | ------------------------------------------------ | ----------------------------------------------------- |
| `*_spack.sh`   | Spack: the argument is a Spack compiler spec     | The view of the Spack env in `spack_envs/<os>`        |
| `*_nodeps*.sh` | `CC`, `CXX`, `MPICC`, `MPICXX`, or else the PATH | uv: `pyproject.toml` and `uv.lock` in this repository |

### `*_spack.sh`

Activate the env before you build.  The env gives the Python version, the
Python packages, and the optional dependencies of SST.

```bash
conf=/path/to/sst-build-conf
spack env activate "${conf}"/spack_envs/linux
spack concretize
spack install
"${conf}"/buildscripts/core_autotools_noflags_spack.sh gcc@13.2.0
"${conf}"/buildscripts/elements_autotools_noflags_spack.sh gcc@13.2.0
```

### `*_nodeps*.sh`

These scripts do not use Spack.  The compilers come from `CC` and `CXX`, or
else `gcc` and `g++` on the PATH.  MPI comes from `MPICC` and `MPICXX`, or
else `mpicc` and `mpicxx` on the PATH.  Python 3.9 and its packages come from
uv, in `.venv` in this repository.

```bash
conf=/path/to/sst-build-conf
export CC=clang CXX=clang++
"${conf}"/buildscripts/core_autotools_noflags_nodeps.sh
"${conf}"/buildscripts/elements_autotools_noflags_nodeps.sh
```

The build directories get a suffix from the compiler, for example
`clang18.1.8`.  The scripts read the vendor and the version from the
compiler.  An argument replaces this suffix, for example for a variant such as
`CLANG_LIBCXX=1` that the compiler does not show.

To change the Python packages, edit `pyproject.toml` and run `uv lock`.

## Running SST

SST runs the base Python interpreter, not the one in the venv or the Spack
view.  The core build writes `bin/sst-env.sh` in the install directory.  It
puts the install directory on the PATH and the Python packages on the
PYTHONPATH.  Source it in each new shell.  You do not need Spack or uv
commands to run SST.

```bash
source install_autotools_noflags_nodeps_clang18.1.8/bin/sst-env.sh
sst-test-core
sst-test-elements -w "*merlin*"
```
