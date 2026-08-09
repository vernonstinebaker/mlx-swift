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

`mlx` is a git submodule, not a vendored copy. It tracks upstream main at a
revision containing [ml-explore/mlx#4086][fix], which restores strict weak
ordering for `Device` and `Stream` under the Xcode 27 SDK.

[fix]: https://github.com/ml-explore/mlx/pull/4086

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
