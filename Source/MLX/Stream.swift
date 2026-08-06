// Copyright © 2024 Apple Inc.

import Cmlx
import Foundation

/// Parameter type for all MLX operations.
///
/// Use this to control where operations are evaluated:
///
/// ```swift
/// // produced on cpu
/// let a = MLXRandom.uniform([100, 100], stream: .cpu)
///
/// // produced on gpu
/// let b = MLXRandom.uniform([100, 100], stream: .gpu)
/// ```
///
/// If omitted it will use the ``default``, which will be ``Device/gpu`` unless
/// set otherwise.
///
/// ### See Also
/// - <doc:using-streams>
/// - ``Stream``
/// - ``Device``
public struct StreamOrDevice: Sendable, CustomStringConvertible, Equatable {

    public let stream: Stream

    private init(_ stream: Stream) {
        self.stream = stream
    }

    /// The default stream on the default device.
    ///
    /// This will be ``Device/gpu`` unless ``Device/setDefault(device:)``
    /// sets it otherwise.
    public static var `default`: StreamOrDevice {
        let device = Device.defaultDevice()
        return StreamOrDevice(Stream.scopedStream(for: device) ?? Device.defaultStream())
    }

    public static func device(_ device: Device) -> StreamOrDevice {
        StreamOrDevice(Stream.scopedStream(for: device) ?? Stream.defaultStream(device))
    }

    /// The ``Stream/defaultStream(_:)`` on the ``Device/cpu``
    public static var cpu: StreamOrDevice { device(.cpu) }

    /// The ``Stream/defaultStream(_:)`` on the ``Device/gpu``
    ///
    /// ### See Also
    /// - ``GPU``
    public static var gpu: StreamOrDevice { device(.gpu) }

    public static func stream(_ stream: Stream) -> StreamOrDevice {
        StreamOrDevice(stream)
    }

    /// Internal context -- used with Cmlx calls.
    public var ctx: mlx_stream {
        stream.ctx
    }

    public var description: String {
        stream.description
    }
}

/// A stream of evaluation attached to a particular device.
///
/// Typically this is used via the `stream: ` parameter on a method with a ``StreamOrDevice``:
///
/// ```swift
/// let a: MLXArray ...
/// let result = sqrt(a, stream: .gpu)
/// ```
///
/// Read more at <doc:using-streams>.
///
/// ### See Also
/// - <doc:using-streams>
/// - ``StreamOrDevice``
/// Box for passing Swift closures through C void* context.
private class ClosureBox {
    let closure: () -> Void
    init(_ closure: @escaping () -> Void) { self.closure = closure }
}

public final class Stream: @unchecked Sendable, Equatable {

    let ctx: mlx_stream

    public static let gpu = Stream(mlx_default_gpu_stream_new())
    public static let cpu = Stream(mlx_default_cpu_stream_new())

    @TaskLocal static var scopedStreams: [DeviceType: Stream] = [:]

    static func scopedStream(for device: Device) -> Stream? {
        guard let deviceType = device.deviceType else { return nil }
        return scopedStreams[deviceType]
    }

    /// Set the ``StreamOrDevice/default`` scoped to a Task.
    public static func withNewDefaultStream<R>(device: Device? = nil, _ body: () throws -> R)
        rethrows -> R
    {
        let device = device ?? Device.defaultDevice()
        return try withDefaultStream(Stream(device), body)
    }

    /// Set the ``StreamOrDevice/default`` scoped to a Task.
    public static func withNewDefaultStream<R>(
        device: Device? = nil, _ body: () async throws -> R
    ) async rethrows -> R {
        let device = device ?? Device.defaultDevice()
        return try await withDefaultStream(Stream(device), body)
    }

    public static func withDefaultStream<R>(_ stream: Stream, _ body: () throws -> R)
        rethrows -> R
    {
        guard let deviceType = stream.deviceType else {
            return try body()
        }
        var streams = scopedStreams
        streams[deviceType] = stream
        return try $scopedStreams.withValue(streams, operation: body)
    }

    public static func withDefaultStream<R>(
        _ stream: Stream, _ body: () async throws -> R
    ) async rethrows -> R {
        guard let deviceType = stream.deviceType else {
            return try await body()
        }
        var streams = scopedStreams
        streams[deviceType] = stream
        return try await $scopedStreams.withValue(streams, operation: body)
    }

    public static func withDefaultStreams<R>(
        _ streams: [DeviceType: Stream], _ body: () throws -> R
    ) rethrows -> R {
        var mergedStreams = scopedStreams
        mergedStreams.merge(streams) { _, replacement in replacement }
        return try $scopedStreams.withValue(mergedStreams, operation: body)
    }

    public static func withDefaultStreams<R>(
        _ streams: [DeviceType: Stream], _ body: () async throws -> R
    ) async rethrows -> R {
        var mergedStreams = scopedStreams
        mergedStreams.merge(streams) { _, replacement in replacement }
        return try await $scopedStreams.withValue(mergedStreams, operation: body)
    }

    /// Set the C++ process-wide default stream (zero overhead, no @TaskLocal).
    ///
    /// This calls `mlx_set_default_stream()` directly — the C++ scheduler's
    /// `default_streams_` map is updated immediately. All subsequent MLX ops
    /// that use the default stream will dispatch to this stream's thread/queue.
    ///
    /// Use with `restoreDefault()` to bracket generation loops:
    /// ```swift
    /// let genStream = Stream(Device.defaultDevice())
    /// Stream.setDefault(genStream)  // model ops → generation stream
    /// asyncEval(token)              // submitted to generation stream
    /// Stream.restoreDefault()       // item() → default stream (no contention)
    /// let value = token.item(Int.self)
    /// ```
    public static func setDefault(_ stream: Stream) {
        mlx_set_default_stream(stream.ctx)
    }

    /// Restore the original default stream for the device.
    public static func restoreDefault(device: Device = Device.defaultDevice()) {
        let defaultStream = Stream.defaultStream(device)
        mlx_set_default_stream(defaultStream.ctx)
    }

    /// Run a closure with this stream as the C++ default. Zero per-call overhead.
    ///
    /// Sets the C++ scheduler's default stream, runs the closure, restores the
    /// original — all in one C++ call. No Swift `@TaskLocal`, no per-iteration
    /// stream switching overhead. Matches Python's `with mx.stream(s): ...`
    ///
    /// - Parameter body: Closure to run with this stream as default.
    public func runWith(_ body: @escaping () -> Void) {
        // Use Unmanaged to pass the closure as a void* context to C
        let box = ClosureBox(body)
        let unmanaged = Unmanaged.passRetained(box)
        mlx_stream_run_with(ctx, { context in
            let box = Unmanaged<ClosureBox>.fromOpaque(context!).takeRetainedValue()
            box.closure()
        }, unmanaged.toOpaque())
    }

    init(_ ctx: mlx_stream) {
        self.ctx = ctx
    }

    /// Default stream on the default device.
    public init() {
        let device = Device.defaultDevice()
        var ctx = mlx_stream_new()
        mlx_get_default_stream(&ctx, device.ctx)
        self.ctx = ctx
    }

    @available(*, deprecated, message: "use init(Device) -- index not supported")
    public init(index: Int32, _ device: Device) {
        self.ctx = evalLock.withLock {
            mlx_stream_new_device(device.ctx)
        }
    }

    /// New stream on the given device.
    ///
    /// See also ``withNewDefaultStream(device:_:)-5bwc3``
    public init(_ device: Device) {
        self.ctx = evalLock.withLock {
            mlx_stream_new_device(device.ctx)
        }
    }

    public static func threadUnsafe(_ device: Device = Device.defaultDevice()) -> Stream {
        Stream(evalLock.withLock {
            mlx_stream_new_thread_unsafe_device(device.ctx)
        })
    }

    public var deviceType: DeviceType? {
        var device = mlx_device_new()
        mlx_stream_get_device(&device, ctx)
        defer { mlx_device_free(device) }
        var type = MLX_CPU
        mlx_device_get_type(&type, device)
        return switch type {
        case MLX_CPU: .cpu
        case MLX_GPU: .gpu
        default: nil
        }
    }

    deinit {
        _ = evalLock.withLock {
            mlx_stream_free(ctx)
        }
    }

    /// Synchronize with the given stream
    public func synchronize() {
        _ = evalLock.withLock {
            mlx_synchronize(ctx)
        }
    }

    static public func defaultStream(_ device: Device) -> Stream {
        switch device.deviceType {
        case .cpu: .cpu
        case .gpu: .gpu
        default: fatalError("Unexpected device type: \(device)")
        }
    }

    public static func == (lhs: Stream, rhs: Stream) -> Bool {
        mlx_stream_equal(lhs.ctx, rhs.ctx)
    }
}

extension Stream: CustomStringConvertible {
    public var description: String {
        var s = mlx_string_new()
        mlx_stream_tostring(&s, ctx)
        defer { mlx_string_free(s) }
        return String(cString: mlx_string_data(s), encoding: .utf8)!
    }
}
