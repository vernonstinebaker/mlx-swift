# Using Streams

Controlling where your computations are evaluated.

## Specifying the Stream

All operations (including random number generation) take an optional
argument `stream`. The `stream` specifies which
`Stream` the operation should run on. If the stream is unspecified then
the operation is run on the default stream of the default device:
``Stream/defaultStream(_:)``.  The `stream` can also
be a ``Device`` (e.g. `stream: .cpu`) in which case the operation is
run on the default stream of the provided device.

For example:

```swift
// produced on cpu
let a = MLXRandom.uniform([100, 100], stream: .cpu)

// produced on gpu
let b = MLXRandom.uniform([100, 100], stream: .gpu)
```

The parameter is of type ``StreamOrDevice`` and can be initialized with
a stream, device, or some defaults like ``StreamOrDevice/gpu``.

If you want to execute a block of code on a specific device you can use
``using(device:fn:)``.

For example:

```swift
using(device: .gpu) {
    // this code will run on gpu
    let a = MLXRandom.uniform([100, 100])
    let b = MLXRandom.uniform([100, 100])
}
```

Read more in <doc:unified-memory>.

## Streams and Threads

`Stream`s created by mlx-swift can be used from any thread. A stream produced on
one thread may be captured by a `Task` or handed to another thread and evaluated
there:

```swift
await withTaskGroup(of: Void.self) { group in
    for _ in 0 ..< 4 {
        group.addTask {
            // the default stream works here even though it was created elsewhere
            let a = MLXRandom.uniform([100, 100])
            eval(a)
        }
    }
}
```

This is not free. mlx streams are otherwise thread affine -- a stream's GPU
command encoder is registered per thread, and using it from another thread
raises "There is no Stream(gpu, N) in current thread." mlx-swift therefore
creates its streams with mlx's `new_thread_unsafe_stream`, which registers the
encoder globally, and mlx applies no synchronization of its own to those
streams. mlx-swift serializes all evaluation internally, which is what makes
this safe.

Two consequences:

- Concurrent work on the same stream is serialized, so threads do not buy
  parallel GPU throughput. Use them for structuring work, not for speed.
- If you drop below mlx-swift and call `Cmlx` functions directly, you are
  outside that serialization and are responsible for it yourself.

`Stream()` is the exception: it returns mlx's default stream for the *calling*
thread and cannot be shared. Prefer ``StreamOrDevice/default`` or
``Stream/defaultStream(_:)``.
