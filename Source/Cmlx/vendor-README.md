# vendored code

Local copies of code that cannot be pulled as part of the swiftpm build.

## json

This is https://github.com/nlohmann/json/releases/download/v3.11.3/json.tar.xz

## metal-cpp

This comes from https://developer.apple.com/metal/cpp/ specifically:

- https://developer.apple.com/metal/cpp/files/metal-cpp_macOS15_iOS18-beta.zip

Note that `metal-cpp.patch` has been applied to the contents of that zip.

## fmt

This is https://github.com/fmtlib/fmt.git tag 12.1.0

## mlx

`mlx` is a git submodule, not a vendored copy, but `mlx.patch` is applied on top
of the checkout. Run `./tools/patch-mlx.sh` after `git submodule update` --
`git submodule update` restores the submodule to a pristine checkout and drops
the patch. `./tools/update-mlx.sh` applies it as part of a version bump.

`mlx.patch` currently fixes `Device::operator<` and `Stream::operator<`, which
were introduced in mlx v0.31.2 as:

```cpp
return device < rhs.device || index < rhs.index;
```

That is not a strict weak ordering: for `a = {index: 1, cpu}` and
`b = {index: 0, gpu}` both `a < b` and `b < a` are true. v0.31.2 also changed
`eval_impl` to key `std::set<Stream> open_streams` on the whole `Stream` rather
than on `stream.index`, so every `eval()` now runs that comparator -- the set
can both hold duplicate streams and fail to find ones it holds. libc++ detects
it and aborts when built with `_LIBCPP_HARDENING_MODE_DEBUG` (the Xcode 27 SDK),
which takes out any test that mixes cpu and gpu streams.

Fixed upstream by [ml-explore/mlx#4086][fix] (reported as
[ml-explore/mlx#4083][issue]), but not in any release yet -- v0.32.0 is the
newest tag and the fix landed after it. The patch is byte-identical to that
commit, so `patch-mlx.sh` sees it as already applied once mlx carries the fix
and does nothing. **Delete `mlx.patch`, `tools/patch-mlx.sh`, the call in
`update-mlx.sh`, the `PATCH_COMMAND` in `CMakeLists.txt`, the CI steps, and the
`README.md` note when mlx is next bumped to a release containing #4086.**

[fix]: https://github.com/ml-explore/mlx/pull/4086
[issue]: https://github.com/ml-explore/mlx/issues/4083

## mlx-swift additions to the Cmlx module

`include/mlx-swift-stream.h` and `mlx-conditional/mlx-swift-stream.cpp` are
mlx-swift's own C entry points for mlx C++ APIs that `mlx-c` does not bind.
`include/mlx.h` pulls the header into the `Cmlx` module and
`tools/update-mlx-xcodeproj.sh` emits the `include-framework` copy.

Currently just `mlx_swift_new_thread_unsafe_stream`, wrapping mlx's
`new_thread_unsafe_stream` (added upstream in
[ml-explore/mlx#3578](https://github.com/ml-explore/mlx/pull/3578) for language
bindings that do their own locking). Remove it if `mlx-c` gains a binding --
see `Source/MLX/Documentation.docc/Articles/using-streams.md` for why mlx-swift
needs it.
