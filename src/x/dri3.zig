/// DRI3 extension - https://gitlab.freedesktop.org/xorg/proto/xorgproto/-/blob/master/dri3proto.txt
const std = @import("std");
const builtin = @import("builtin");
const x11 = @import("../x.zig");
const test_fds = @import("../test/fds.zig");

pub const name: x11.Slice(u16, [*]const u8) = .initComptime("DRI3");

pub const Opcode = enum(u8) {
    query_version = 0,
    open = 1,
    pixmap_from_buffer = 2,
    buffer_from_pixmap = 3,
    fence_from_fd = 4,
    fd_from_fence = 5,
    get_supported_modifiers = 6, // version 1.2
    pixmap_from_buffers = 7, // version 1.2
    buffers_from_pixmap = 8, // version 1.2
    set_drm_device_in_use = 9, // version 1.3
    import_syncobj = 10, // version 1.4
    free_syncobj = 11, // version 1.4
};

/// A DRM timeline syncobj ImportSyncobj imported, an id from the client's
/// range.
pub const Syncobj = enum(u32) { _ };

/// The version with GetSupportedModifiers and PixmapFromBuffers.
pub const modifiers_version: Version = .{ .major = 1, .minor = 2 };

pub const Version = struct {
    major: u32,
    minor: u32,
    pub fn atLeast(v: Version, other: Version) bool {
        return v.major > other.major or (v.major == other.major and v.minor >= other.minor);
    }
};

pub fn queryVersion(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    major_version: u32,
    minor_version: u32,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // major version
        + 4 // minor version
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.query_version),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, major_version);
    try x11.writeInt(sink.writer, &offset, u32, minor_version);
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

/// Asks for an fd of the DRM device the server renders with on the drawable's
/// screen, for a client to render for it on the same one. provider is a RandR
/// provider, or 0 for the screen's. The fd comes with the reply, which a
/// client reads with recvmsg: its header's second byte is the number of fds,
/// 1, and its 24 bytes after the header are unused.
pub fn open(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    drawable: x11.Drawable,
    provider: u32,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // drawable
        + 4 // provider
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.open),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(drawable));
    try x11.writeInt(sink.writer, &offset, u32, provider);
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

/// Asks for the format modifiers the server takes dma-bufs of the depth and
/// bits per pixel with, for pixmaps presented into the window. The reply,
/// stage3.dri3_GetSupportedModifiers, is followed by the window's modifiers,
/// the ones the server considers best for its current configuration, such
/// as by avoiding composition, which can be none, then the screen's. Since
/// version 1.2.
pub fn getSupportedModifiers(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    window: x11.Window,
    depth: u8,
    bpp: u8,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // window
        + 1 // depth
        + 1 // bpp
        + 2 // unused
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.get_supported_modifiers),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(window));
    try x11.writeAll(sink.writer, &offset, &[_]u8{ depth, bpp, 0, 0 });
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

/// One plane of a dma-buf image.
pub const Plane = struct {
    fd: std.posix.fd_t,
    /// The bytes from one row to the next.
    stride: u32,
    offset: u32,
};

pub const PixmapFromBuffersArgs = struct {
    pixmap: x11.Pixmap,
    /// A window on the screen the pixmap is for.
    window: x11.Window,
    width: u16,
    height: u16,
    /// 1 to 4.
    planes: []const Plane,
    depth: u8,
    bpp: u8,
    modifier: u64,
};

/// Makes a pixmap of a dma-buf image, one fd per plane. Passes the fds with
/// x11.sendWithFds, whose requirements apply: `socket` must be the unix socket
/// `sink.writer` writes to. Since version 1.2. Only implemented on Linux.
pub fn pixmapFromBuffers(
    sink: *x11.RequestSink,
    socket: std.posix.fd_t,
    ext_opcode: u8,
    args: PixmapFromBuffersArgs,
) x11.SendWithFdsError!void {
    if (builtin.os.tag != .linux) {
        @compileError("dri3.pixmapFromBuffers is only implemented on Linux");
    }
    std.debug.assert(args.planes.len >= 1 and args.planes.len <= 4);
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // pixmap
        + 4 // window
        + 1 // number of buffers
        + 3 // unused
        + 2 // width
        + 2 // height
        + 4 * 8 // a stride and an offset for each of 4 planes
        + 1 // depth
        + 1 // bpp
        + 2 // unused
        + 8 // modifier
    ;
    var msg: [msg_len]u8 = @splat(0);
    msg[0] = ext_opcode;
    msg[1] = @backingInt(Opcode.pixmap_from_buffers);
    std.mem.writeInt(u16, msg[2..4], msg_len >> 2, x11.native_endian);
    std.mem.writeInt(u32, msg[4..8], @backingInt(args.pixmap), x11.native_endian);
    std.mem.writeInt(u32, msg[8..12], @backingInt(args.window), x11.native_endian);
    msg[12] = @intCast(args.planes.len);
    std.mem.writeInt(u16, msg[16..18], args.width, x11.native_endian);
    std.mem.writeInt(u16, msg[18..20], args.height, x11.native_endian);
    for (args.planes, 0..) |plane, index| {
        const at = 20 + index * 8;
        std.mem.writeInt(u32, msg[at..][0..4], plane.stride, x11.native_endian);
        std.mem.writeInt(u32, msg[at + 4 ..][0..4], plane.offset, x11.native_endian);
    }
    msg[52] = args.depth;
    msg[53] = args.bpp;
    std.mem.writeInt(u64, msg[56..64], args.modifier, x11.native_endian);

    var fds: [4]std.posix.fd_t = undefined;
    for (args.planes, fds[0..args.planes.len]) |plane, *fd| fd.* = plane.fd;
    try x11.sendWithFds(sink, socket, &msg, fds[0..args.planes.len], "DRI3 PixmapFromBuffers");
}

pub const PixmapFromBufferArgs = struct {
    /// The dma-buf.
    fd: std.posix.fd_t,
    pixmap: x11.Pixmap,
    /// The pixmap is for this drawable's screen.
    drawable: x11.Drawable,
    /// The buffer's size in bytes.
    size: u32,
    width: u16,
    height: u16,
    /// The bytes from one row to the next. The protocol gives it 16 bits, so a
    /// buffer with longer rows can't be passed.
    stride: u16,
    depth: u8,
    bpp: u8,
};

/// Makes a pixmap of a dma-buf with one plane at offset 0. The request has no
/// modifier, so the server's driver decides how to read the buffer. Passes the
/// fd with x11.sendWithFds, whose requirements apply: `socket` must be the unix
/// socket `sink.writer` writes to. Since version 1.0. Only implemented on Linux.
pub fn pixmapFromBuffer(
    sink: *x11.RequestSink,
    socket: std.posix.fd_t,
    ext_opcode: u8,
    args: PixmapFromBufferArgs,
) x11.SendWithFdsError!void {
    if (builtin.os.tag != .linux) {
        @compileError("dri3.pixmapFromBuffer is only implemented on Linux");
    }
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // pixmap
        + 4 // drawable
        + 4 // size
        + 2 // width
        + 2 // height
        + 2 // stride
        + 1 // depth
        + 1 // bpp
    ;
    var msg: [msg_len]u8 = undefined;
    msg[0] = ext_opcode;
    msg[1] = @backingInt(Opcode.pixmap_from_buffer);
    std.mem.writeInt(u16, msg[2..4], msg_len >> 2, x11.native_endian);
    std.mem.writeInt(u32, msg[4..8], @backingInt(args.pixmap), x11.native_endian);
    std.mem.writeInt(u32, msg[8..12], @backingInt(args.drawable), x11.native_endian);
    std.mem.writeInt(u32, msg[12..16], args.size, x11.native_endian);
    std.mem.writeInt(u16, msg[16..18], args.width, x11.native_endian);
    std.mem.writeInt(u16, msg[18..20], args.height, x11.native_endian);
    std.mem.writeInt(u16, msg[20..22], args.stride, x11.native_endian);
    msg[22] = args.depth;
    msg[23] = args.bpp;
    try x11.sendWithFds(sink, socket, &msg, &.{args.fd}, "DRI3 PixmapFromBuffer");
}

/// Imports the DRM timeline syncobj of `fd` as `syncobj`, on the server's
/// device for the drawable's screen, for present.presentPixmapSynced. Passes
/// the fd with x11.sendWithFds, whose requirements apply: `socket` must be the
/// unix socket `sink.writer` writes to. Since version 1.4. Only implemented
/// on Linux.
pub fn importSyncobj(
    sink: *x11.RequestSink,
    socket: std.posix.fd_t,
    ext_opcode: u8,
    syncobj: Syncobj,
    drawable: x11.Drawable,
    fd: std.posix.fd_t,
) x11.SendWithFdsError!void {
    if (builtin.os.tag != .linux) {
        @compileError("dri3.importSyncobj is only implemented on Linux");
    }
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // syncobj
        + 4 // drawable
    ;
    var msg: [msg_len]u8 = undefined;
    msg[0] = ext_opcode;
    msg[1] = @backingInt(Opcode.import_syncobj);
    std.mem.writeInt(u16, msg[2..4], msg_len >> 2, x11.native_endian);
    std.mem.writeInt(u32, msg[4..8], @backingInt(syncobj), x11.native_endian);
    std.mem.writeInt(u32, msg[8..12], @backingInt(drawable), x11.native_endian);
    try x11.sendWithFds(sink, socket, &msg, &.{fd}, "DRI3 ImportSyncobj");
}

/// Frees what ImportSyncobj made, once the server's pending work with it is
/// done. Since version 1.4.
pub fn freeSyncobj(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    syncobj: Syncobj,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // syncobj
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.free_syncobj),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(syncobj));
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

test importSyncobj {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const sockets = try test_fds.socketpair(.{});
    defer for (sockets) |socket| test_fds.closeFd(socket);
    const memfd = try test_fds.memfd();
    defer test_fds.closeFd(memfd);

    var writer: std.Io.Writer = .fixed(&.{});
    var sink: x11.RequestSink = .{ .writer = &writer };
    try importSyncobj(
        &sink,
        sockets[0],
        140,
        @fromBackingInt(0x200003),
        @fromBackingInt(0x400002),
        memfd,
    );
    try std.testing.expectEqual(1, sink.sequence);

    var msg: [12]u8 = undefined;
    var received: test_fds.Received = .{};
    defer received.close();
    try received.recv(sockets[1], &msg);
    try std.testing.expectEqual(msg.len, received.size);
    try std.testing.expectEqual(1, received.fd_count);
    try std.testing.expectEqual(try test_fds.inode(memfd), try test_fds.inode(received.fds[0]));
    try std.testing.expectEqualSlices(u8, &.{ 140, 10 }, msg[0..2]);
    try std.testing.expectEqual(3, std.mem.readInt(u16, msg[2..4], x11.native_endian));
    try std.testing.expectEqual(0x200003, std.mem.readInt(u32, msg[4..8], x11.native_endian));
    try std.testing.expectEqual(0x400002, std.mem.readInt(u32, msg[8..12], x11.native_endian));
}

test freeSyncobj {
    var buffer: [8]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    var sink: x11.RequestSink = .{ .writer = &writer };
    try freeSyncobj(&sink, 140, @fromBackingInt(0x200003));
    try std.testing.expectEqual(1, sink.sequence);
    try std.testing.expectEqual(8, writer.end);
    try std.testing.expectEqualSlices(u8, &.{ 140, 11 }, buffer[0..2]);
    try std.testing.expectEqual(2, std.mem.readInt(u16, buffer[2..4], x11.native_endian));
    try std.testing.expectEqual(0x200003, std.mem.readInt(u32, buffer[4..8], x11.native_endian));
}

test pixmapFromBuffers {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const sockets = try test_fds.socketpair(.{});
    defer for (sockets) |socket| test_fds.closeFd(socket);
    var memfds: [2]i32 = undefined;
    var memfd_count: usize = 0;
    defer for (memfds[0..memfd_count]) |memfd| test_fds.closeFd(memfd);
    for (&memfds) |*memfd| {
        memfd.* = try test_fds.memfd();
        memfd_count += 1;
    }

    var writer: std.Io.Writer = .fixed(&.{});
    var sink: x11.RequestSink = .{ .writer = &writer };
    try pixmapFromBuffers(&sink, sockets[0], 140, .{
        .pixmap = @fromBackingInt(0x200001),
        .window = @fromBackingInt(0x400002),
        .width = 640,
        .height = 480,
        .planes = &.{
            .{ .fd = memfds[0], .stride = 2560, .offset = 64 },
            .{ .fd = memfds[1], .stride = 1280, .offset = 128 },
        },
        .depth = 24,
        .bpp = 32,
        .modifier = 0x0300000000606014,
    });
    try std.testing.expectEqual(1, sink.sequence);

    var msg: [64]u8 = undefined;
    var received: test_fds.Received = .{};
    defer received.close();
    try received.recv(sockets[1], &msg);
    try std.testing.expectEqual(msg.len, received.size);
    try std.testing.expectEqual(2, received.fd_count);
    for (memfds, received.fds[0..2]) |sent, got| {
        try std.testing.expectEqual(try test_fds.inode(sent), try test_fds.inode(got));
    }

    try std.testing.expectEqual(140, msg[0]);
    try std.testing.expectEqual(7, msg[1]);
    try std.testing.expectEqual(16, std.mem.readInt(u16, msg[2..4], x11.native_endian));
    try std.testing.expectEqual(0x200001, std.mem.readInt(u32, msg[4..8], x11.native_endian));
    try std.testing.expectEqual(0x400002, std.mem.readInt(u32, msg[8..12], x11.native_endian));
    try std.testing.expectEqual(2, msg[12]);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0 }, msg[13..16]);
    try std.testing.expectEqual(640, std.mem.readInt(u16, msg[16..18], x11.native_endian));
    try std.testing.expectEqual(480, std.mem.readInt(u16, msg[18..20], x11.native_endian));
    try std.testing.expectEqual(2560, std.mem.readInt(u32, msg[20..24], x11.native_endian));
    try std.testing.expectEqual(64, std.mem.readInt(u32, msg[24..28], x11.native_endian));
    try std.testing.expectEqual(1280, std.mem.readInt(u32, msg[28..32], x11.native_endian));
    try std.testing.expectEqual(128, std.mem.readInt(u32, msg[32..36], x11.native_endian));
    // the spec: an unused plane's stride and offset are zero
    try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(0)), msg[36..52]);
    try std.testing.expectEqual(24, msg[52]);
    try std.testing.expectEqual(32, msg[53]);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0 }, msg[54..56]);
    try std.testing.expectEqual(
        0x0300000000606014,
        std.mem.readInt(u64, msg[56..64], x11.native_endian),
    );
}

test pixmapFromBuffer {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const sockets = try test_fds.socketpair(.{});
    defer for (sockets) |socket| test_fds.closeFd(socket);
    const memfd = try test_fds.memfd();
    defer test_fds.closeFd(memfd);

    var writer: std.Io.Writer = .fixed(&.{});
    var sink: x11.RequestSink = .{ .writer = &writer };
    try pixmapFromBuffer(&sink, sockets[0], 140, .{
        .fd = memfd,
        .pixmap = @fromBackingInt(0x200001),
        .drawable = @fromBackingInt(0x400002),
        .size = 1232896,
        .width = 640,
        .height = 480,
        .stride = 2560,
        .depth = 24,
        .bpp = 32,
    });
    try std.testing.expectEqual(1, sink.sequence);

    var msg: [24]u8 = undefined;
    var received: test_fds.Received = .{};
    defer received.close();
    try received.recv(sockets[1], &msg);
    try std.testing.expectEqual(msg.len, received.size);
    try std.testing.expectEqual(1, received.fd_count);
    try std.testing.expectEqual(try test_fds.inode(memfd), try test_fds.inode(received.fds[0]));

    try std.testing.expectEqual(140, msg[0]);
    try std.testing.expectEqual(2, msg[1]);
    try std.testing.expectEqual(6, std.mem.readInt(u16, msg[2..4], x11.native_endian));
    try std.testing.expectEqual(0x200001, std.mem.readInt(u32, msg[4..8], x11.native_endian));
    try std.testing.expectEqual(0x400002, std.mem.readInt(u32, msg[8..12], x11.native_endian));
    try std.testing.expectEqual(1232896, std.mem.readInt(u32, msg[12..16], x11.native_endian));
    try std.testing.expectEqual(640, std.mem.readInt(u16, msg[16..18], x11.native_endian));
    try std.testing.expectEqual(480, std.mem.readInt(u16, msg[18..20], x11.native_endian));
    try std.testing.expectEqual(2560, std.mem.readInt(u16, msg[20..22], x11.native_endian));
    try std.testing.expectEqual(24, msg[22]);
    try std.testing.expectEqual(32, msg[23]);
}
