/// MIT-SHM extension - https://www.x.org/releases/current/doc/xextproto/shm.html
///
/// Lets a client on the same machine as the X server share memory with it,
/// so image data can be handed to the server without copying it through the
/// socket. Only the fd-based requests (version 1.2+) are implemented here,
/// System V segments (Attach/CreatePixmap) are not.
const builtin = @import("builtin");
const std = @import("std");
const x11 = @import("../x.zig");
const test_fds = @import("../test/fds.zig");

pub const name: x11.Slice(u16, [*]const u8) = .initComptime("MIT-SHM");

/// AttachFd requires version 1.2.
pub const attach_fd_version: Version = .{ .major = 1, .minor = 2 };

pub const Version = struct {
    major: u16,
    minor: u16,
    pub fn atLeast(v: Version, other: Version) bool {
        return v.major > other.major or (v.major == other.major and v.minor >= other.minor);
    }
};

/// An attached shared memory segment (SHMSEG). Allocate it from the client's
/// resource id range like any other resource.
pub const Seg = enum(u32) {
    none = 0,
    _,
    pub fn format(v: Seg, writer: *std.Io.Writer) error{WriteFailed}!void {
        switch (v) {
            .none => try writer.writeAll("none"),
            _ => |d| try writer.print("ShmSeg({d})", .{@backingInt(d)}),
        }
    }
};

pub const Opcode = enum(u8) {
    QueryVersion = 0,
    // Attach = 1, // System V segments, not implemented
    Detach = 2,
    PutImage = 3,
    // GetImage = 4,
    // CreatePixmap = 5,
    AttachFd = 6, // version 1.2
    // CreateSegment = 7, // version 1.2
};

/// Event codes, relative to the extension's event_base.
pub const EventCode = enum(u8) {
    Completion = 0,
};

pub const ImageFormat = enum(u8) {
    xy_bitmap = 0,
    xy_pixmap = 1,
    z_pixmap = 2,
};

/// Sent after the server has finished reading the segment for a PutImage
/// request that had `send_event` set. Once received, the client may write
/// to that part of the segment again.
pub const Completion = extern struct {
    kind: u8,
    unused: u8,
    sequence: u16,
    drawable: x11.Drawable,
    minor_event: u16,
    major_event: u8,
    unused2: u8,
    seg: Seg,
    offset: u32,
    unused3: [12]u8,

    comptime {
        std.debug.assert(@sizeOf(Completion) == 32);
    }

    /// Returns the Completion if the given extension event is one, null otherwise.
    pub fn fromEvent(event: *const x11.servermsg.ExtensionEvent, event_base: u8) ?Completion {
        if (event.kind != event_base + @backingInt(EventCode.Completion)) return null;
        return std.mem.bytesToValue(Completion, std.mem.asBytes(event));
    }
};

pub const request = struct {
    pub fn QueryVersion(sink: *x11.RequestSink, ext_opcode: u8) error{WriteFailed}!void {
        const msg_len =
            2 // extension and command opcodes
            + 2 // request length
        ;
        var offset: usize = 0;
        try x11.writeAll(sink.writer, &offset, &[_]u8{
            ext_opcode,
            @backingInt(Opcode.QueryVersion),
        });
        try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
        std.debug.assert(offset == msg_len);
        sink.sequence +%= 1;
    }

    pub fn Detach(sink: *x11.RequestSink, ext_opcode: u8, seg: Seg) error{WriteFailed}!void {
        const msg_len =
            2 // extension and command opcodes
            + 2 // request length
            + 4 // shmseg
        ;
        var offset: usize = 0;
        try x11.writeAll(sink.writer, &offset, &[_]u8{
            ext_opcode,
            @backingInt(Opcode.Detach),
        });
        try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
        try x11.writeInt(sink.writer, &offset, u32, @backingInt(seg));
        std.debug.assert(offset == msg_len);
        sink.sequence +%= 1;
    }

    /// Attaches the memory referred to by `fd` (e.g. a memfd) as `seg`. Passes
    /// `fd` with x11.sendWithFds, whose requirements apply: `socket` must be
    /// the unix socket `sink.writer` writes to. Only implemented on Linux.
    pub fn AttachFd(
        sink: *x11.RequestSink,
        socket: std.posix.fd_t,
        ext_opcode: u8,
        seg: Seg,
        fd: std.posix.fd_t,
        read_only: bool,
    ) x11.SendWithFdsError!void {
        if (builtin.os.tag != .linux) @compileError("shm.AttachFd is only implemented on Linux");
        const msg_len =
            2 // extension and command opcodes
            + 2 // request length
            + 4 // shmseg
            + 1 // read only
            + 3 // unused
        ;
        var msg: [msg_len]u8 = undefined;
        msg[0] = ext_opcode;
        msg[1] = @backingInt(Opcode.AttachFd);
        std.mem.writeInt(u16, msg[2..4], msg_len >> 2, x11.native_endian);
        std.mem.writeInt(u32, msg[4..8], @backingInt(seg), x11.native_endian);
        msg[8] = @intFromBool(read_only);
        @memset(msg[9..12], 0);
        try x11.sendWithFds(sink, socket, &msg, &.{fd}, "MIT-SHM AttachFd");
    }

    pub const PutImageArgs = struct {
        drawable: x11.Drawable,
        gc_id: x11.GraphicsContext,
        /// Dimensions of the whole image stored in the segment at `offset`.
        total_width: u16,
        total_height: u16,
        /// The sub-rectangle of the stored image to draw.
        src_x: u16 = 0,
        src_y: u16 = 0,
        src_width: u16,
        src_height: u16,
        dst_x: i16,
        dst_y: i16,
        depth: x11.Depth,
        format: ImageFormat,
        /// Request a Completion event once the server is done reading the segment.
        send_event: bool,
        seg: Seg,
        /// Byte offset of the image within the segment.
        offset: u32,
    };

    pub fn PutImage(sink: *x11.RequestSink, ext_opcode: u8, args: PutImageArgs) error{WriteFailed}!void {
        const msg_len =
            2 // extension and command opcodes
            + 2 // request length
            + 4 // drawable
            + 4 // gc
            + 2 // total width
            + 2 // total height
            + 2 // src x
            + 2 // src y
            + 2 // src width
            + 2 // src height
            + 2 // dst x
            + 2 // dst y
            + 1 // depth
            + 1 // format
            + 1 // send event
            + 1 // unused
            + 4 // shmseg
            + 4 // offset
        ;
        var offset: usize = 0;
        try x11.writeAll(sink.writer, &offset, &[_]u8{
            ext_opcode,
            @backingInt(Opcode.PutImage),
        });
        try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
        try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.drawable));
        try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.gc_id));
        try x11.writeInt(sink.writer, &offset, u16, args.total_width);
        try x11.writeInt(sink.writer, &offset, u16, args.total_height);
        try x11.writeInt(sink.writer, &offset, u16, args.src_x);
        try x11.writeInt(sink.writer, &offset, u16, args.src_y);
        try x11.writeInt(sink.writer, &offset, u16, args.src_width);
        try x11.writeInt(sink.writer, &offset, u16, args.src_height);
        try x11.writeInt(sink.writer, &offset, i16, args.dst_x);
        try x11.writeInt(sink.writer, &offset, i16, args.dst_y);
        try x11.writeAll(sink.writer, &offset, &[_]u8{
            args.depth.byte(),
            @backingInt(args.format),
            @intFromBool(args.send_event),
            0, // unused
        });
        try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.seg));
        try x11.writeInt(sink.writer, &offset, u32, args.offset);
        std.debug.assert(offset == msg_len);
        sink.sequence +%= 1;
    }
};

test "request.AttachFd" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const sockets = try test_fds.socketpair(.{});
    defer for (sockets) |socket| test_fds.closeFd(socket);
    const memfd = try test_fds.memfd();
    defer test_fds.closeFd(memfd);

    for ([_]bool{ false, true }) |read_only| {
        var writer: std.Io.Writer = .fixed(&.{});
        var sink: x11.RequestSink = .{ .writer = &writer };
        try request.AttachFd(&sink, sockets[0], 130, @fromBackingInt(0x200003), memfd, read_only);
        try std.testing.expectEqual(1, sink.sequence);

        var msg: [12]u8 = undefined;
        var received: test_fds.Received = .{};
        defer received.close();
        try received.recv(sockets[1], &msg);
        try std.testing.expectEqual(msg.len, received.size);
        try std.testing.expectEqual(1, received.fd_count);
        try std.testing.expectEqual(
            try test_fds.inode(memfd),
            try test_fds.inode(received.fds[0]),
        );

        try std.testing.expectEqual(130, msg[0]);
        try std.testing.expectEqual(6, msg[1]);
        try std.testing.expectEqual(3, std.mem.readInt(u16, msg[2..4], x11.native_endian));
        try std.testing.expectEqual(0x200003, std.mem.readInt(u32, msg[4..8], x11.native_endian));
        try std.testing.expectEqual(@intFromBool(read_only), msg[8]);
        try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0 }, msg[9..12]);
    }
}
