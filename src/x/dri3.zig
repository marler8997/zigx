/// DRI3 extension - https://gitlab.freedesktop.org/xorg/proto/xorgproto/-/blob/master/dri3proto.txt
const std = @import("std");
const builtin = @import("builtin");
const x11 = @import("../x.zig");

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

pub const PixmapFromBuffersError = error{
    WriteFailed,
    WouldBlock,
    BrokenPipe,
    ConnectionResetByPeer,
    SystemResources,
    /// A security module (e.g. AppArmor or SELinux) doesn't let the fds be
    /// passed to the server.
    AccessDenied,
    /// The process already has RLIMIT_NOFILE fds in flight over unix
    /// sockets (ETOOMANYREFS).
    ProcessFdQuotaExceeded,
};

/// Makes a pixmap of a dma-buf image, one fd per plane.
///
/// The fds are passed as SCM_RIGHTS ancillary data, so the connection must be
/// a unix domain socket and `socket` must be the socket `sink.writer` writes
/// to. This flushes `sink.writer` first so the request stays in order. The
/// caller keeps ownership of the fds; the server holds its own references.
/// Since version 1.2. Only implemented on Linux.
///
/// An invalid `socket` or fd, or a `socket` that isn't a connected unix
/// socket, is a bug in the caller: it panics in safe builds and is
/// unreachable in unsafe ones. An errno sendmsg isn't documented to return
/// panics in every build mode.
pub fn pixmapFromBuffers(
    sink: *x11.RequestSink,
    socket: std.posix.fd_t,
    ext_opcode: u8,
    args: PixmapFromBuffersArgs,
) PixmapFromBuffersError!void {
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

    try sink.writer.flush();

    const Cmsg = extern struct {
        header: std.os.linux.cmsghdr,
        fds: [4]std.posix.fd_t,
    };
    // with only the planes' fds, which is all Linux needs of controllen
    const cmsg_len = @offsetOf(Cmsg, "fds") + @sizeOf(std.posix.fd_t) * args.planes.len;
    var cmsg: Cmsg = .{
        .header = .{
            .len = cmsg_len,
            .level = std.os.linux.SOL.SOCKET,
            .type = std.os.linux.SCM.RIGHTS,
        },
        .fds = undefined,
    };
    for (args.planes, cmsg.fds[0..args.planes.len]) |plane, *fd| fd.* = plane.fd;
    const iov = [_]std.posix.iovec_const{.{ .base = &msg, .len = msg.len }};
    const msghdr: std.os.linux.msghdr_const = .{
        .name = null,
        .namelen = 0,
        .iov = &iov,
        .iovlen = iov.len,
        .control = &cmsg,
        .controllen = cmsg_len,
        .flags = 0,
    };
    const sent: usize = while (true) {
        const rc = std.os.linux.sendmsg(socket, &msghdr, std.os.linux.MSG.NOSIGNAL);
        switch (std.os.linux.errno(rc)) {
            .SUCCESS => break rc,
            .INTR => continue,
            .AGAIN => return error.WouldBlock,
            .PIPE, .NOTCONN => return error.BrokenPipe,
            .CONNRESET => return error.ConnectionResetByPeer,
            .NOBUFS, .NOMEM => return error.SystemResources,
            .ACCES, .PERM => return error.AccessDenied,
            .TOOMANYREFS => return error.ProcessFdQuotaExceeded,
            // `socket` or an fd isn't valid, or `socket` isn't a connected unix socket
            .BADF, .NOTSOCK, .INVAL, .OPNOTSUPP, .DESTADDRREQ, .ISCONN, .FAULT => |e| {
                if (std.debug.runtime_safety) std.debug.panic(
                    "DRI3 PixmapFromBuffers: sendmsg misuse, errno={d}",
                    .{@backingInt(e)},
                );
                unreachable;
            },
            // the list above is wrong, the kernel is newer, or it has a bug
            else => |e| std.debug.panic(
                "DRI3 PixmapFromBuffers: sendmsg returned unexpected errno={d}",
                .{@backingInt(e)},
            ),
        }
    };
    // the fds went with the first byte, any remainder is ordinary request data
    if (sent < msg.len) try sink.writer.writeAll(msg[sent..]);
    sink.sequence +%= 1;
}

test pixmapFromBuffers {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var sockets: [2]i32 = undefined;
    try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.socketpair(
        std.os.linux.AF.UNIX,
        std.os.linux.SOCK.STREAM,
        0,
        &sockets,
    )));
    defer for (sockets) |socket| closeForTest(socket);
    var memfds: [2]i32 = undefined;
    var memfd_count: usize = 0;
    defer for (memfds[0..memfd_count]) |memfd| closeForTest(memfd);
    for (&memfds) |*memfd| {
        const rc = std.os.linux.memfd_create("dri3 test", 0);
        try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(rc));
        memfd.* = @intCast(rc);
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
    const Cmsg = extern struct { header: std.os.linux.cmsghdr, fds: [4]i32 };
    var cmsg: Cmsg = undefined;
    var iov = [_]std.posix.iovec{.{ .base = &msg, .len = msg.len }};
    var msghdr: std.os.linux.msghdr = .{
        .name = null,
        .namelen = 0,
        .iov = &iov,
        .iovlen = iov.len,
        .control = &cmsg,
        .controllen = @sizeOf(Cmsg),
        .flags = 0,
    };
    const received = std.os.linux.recvmsg(sockets[1], &msghdr, 0);
    try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(received));
    const fds_received = if (msghdr.controllen == 0)
        0
    else
        (cmsg.header.len - @offsetOf(Cmsg, "fds")) / @sizeOf(i32);
    defer for (cmsg.fds[0..@min(fds_received, cmsg.fds.len)]) |fd| closeForTest(fd);
    try std.testing.expectEqual(msg.len, received);
    try std.testing.expectEqual(0, msghdr.flags & std.os.linux.MSG.CTRUNC);
    try std.testing.expectEqual(std.os.linux.SOL.SOCKET, cmsg.header.level);
    try std.testing.expectEqual(std.os.linux.SCM.RIGHTS, cmsg.header.type);
    try std.testing.expectEqual(2, fds_received);
    for (memfds, cmsg.fds[0..2]) |sent, got| {
        try std.testing.expectEqual(try inodeForTest(sent), try inodeForTest(got));
    }

    try std.testing.expectEqual(140, msg[0]);
    try std.testing.expectEqual(@backingInt(Opcode.pixmap_from_buffers), msg[1]);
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

fn closeForTest(fd: i32) void {
    std.testing.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.close(fd))) catch
        @panic("close failed");
}

fn inodeForTest(fd: i32) !u64 {
    var statx: std.os.linux.Statx = undefined;
    try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.statx(
        fd,
        "",
        std.os.linux.AT.EMPTY_PATH,
        .{ .INO = true },
        &statx,
    )));
    return statx.ino;
}
