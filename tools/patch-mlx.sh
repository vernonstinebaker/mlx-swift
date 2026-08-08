#!/bin/zsh

# Apply mlx-swift's local patches to the vendored `mlx` submodule.
#
# See Source/Cmlx/vendor-README.md : mlx
#
# This is idempotent -- it is safe to run repeatedly. It must be run after
# `git submodule update`, which restores the submodule to a pristine checkout.
# `tools/update-mlx.sh` runs it as part of a version bump.

set -e

if [[ ! -d Source ]]
then
    echo "Please run from the root of the repository, e.g. ./tools/patch-mlx.sh"
    exit 1
fi

cd Source/Cmlx/mlx

if git apply --reverse --check ../mlx.patch 2>/dev/null
then
    echo "mlx.patch is already applied"
else
    git apply ../mlx.patch
    echo "applied mlx.patch"
fi
