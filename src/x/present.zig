/// Present extension - https://www.x.org/releases/current/doc/presentproto/present.txt
const std = @import("std");
const x11 = @import("../x.zig");

pub const name: x11.Slice(u16, [*]const u8) = .initComptime("Present");

pub const Opcode = enum(u8) {
    query_version = 0,
    pixmap = 1,
    notify_msc = 2,
    select_input = 3,
    query_capabilities = 4, // version 1.2
    pixmap_synced = 5, // version 1.4
};

pub const EventType = enum(u16) {
    configure_notify = 0,
    complete_notify = 1,
    idle_notify = 2,
};

pub const EventMask = packed struct(u32) {
    configure_notify: bool = false,
    complete_notify: bool = false,
    idle_notify: bool = false,
    _padding: u29 = 0,
};

pub const Options = packed struct(u32) {
    async: bool = false,
    copy: bool = false,
    ust: bool = false,
    suboptimal: bool = false,
    async_may_tear: bool = false,
    _padding: u27 = 0,
};

/// QueryCapabilities' reply.
pub const Capabilities = packed struct(u32) {
    async: bool,
    fence: bool,
    ust: bool,
    async_may_tear: bool,
    /// PixmapSynced takes DRI3 syncobjs. Version 1.4.
    syncobj: bool,
    _padding: u27,
};

pub const CompleteKind = enum(u8) {
    pixmap = 0,
    notify_msc = 1,
};

pub const CompleteMode = enum(u8) {
    copy = 0,
    flip = 1,
    skip = 2,
    suboptimal_copy = 3, // version 1.2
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

pub fn selectInput(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    eid: u32,
    window: x11.Window,
    event_mask: EventMask,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // eid
        + 4 // window
        + 4 // event mask
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.select_input),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, eid);
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(window));
    try x11.writeInt(sink.writer, &offset, u32, @bitCast(event_mask));
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

pub fn presentPixmap(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    window: x11.Window,
    pixmap: x11.Pixmap,
    serial: u32,
    options: Options,
    target_msc: u64,
    divisor: u64,
    remainder: u64,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // window
        + 4 // pixmap
        + 4 // serial
        + 4 // valid (REGION, 0 = None)
        + 4 // update (REGION, 0 = None)
        + 2 // x_off
        + 2 // y_off
        + 4 // target_crtc (0 = None)
        + 4 // wait_fence (0 = None)
        + 4 // idle_fence (0 = None)
        + 4 // options
        + 4 // pad
        + 8 // target_msc
        + 8 // divisor
        + 8 // remainder
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.pixmap),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(window));
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(pixmap));
    try x11.writeInt(sink.writer, &offset, u32, serial);
    try x11.writeInt(sink.writer, &offset, u32, 0); // valid = None
    try x11.writeInt(sink.writer, &offset, u32, 0); // update = None
    try x11.writeInt(sink.writer, &offset, i16, 0); // x_off
    try x11.writeInt(sink.writer, &offset, i16, 0); // y_off
    try x11.writeInt(sink.writer, &offset, u32, 0); // target_crtc = None
    try x11.writeInt(sink.writer, &offset, u32, 0); // wait_fence = None
    try x11.writeInt(sink.writer, &offset, u32, 0); // idle_fence = None
    try x11.writeInt(sink.writer, &offset, u32, @bitCast(options));
    try x11.writeInt(sink.writer, &offset, u32, 0); // pad
    try x11.writeInt(sink.writer, &offset, u64, target_msc);
    try x11.writeInt(sink.writer, &offset, u64, divisor);
    try x11.writeInt(sink.writer, &offset, u64, remainder);
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

/// Asks what the server can do presenting to target, a window or a CRTC. The
/// reply is a stage3.present_QueryCapabilities. Since version 1.2.
pub fn queryCapabilities(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    target: u32,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // target
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.query_capabilities),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, target);
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

pub const PixmapSyncedArgs = struct {
    window: x11.Window,
    pixmap: x11.Pixmap,
    serial: u32,
    /// The server reads the pixmap once acquire_point on acquire_syncobj is
    /// signaled, and signals release_point on release_syncobj once it's
    /// done with it. Both are timelines DRI3 ImportSyncobj imported.
    acquire_syncobj: x11.dri3.Syncobj,
    release_syncobj: x11.dri3.Syncobj,
    acquire_point: u64,
    release_point: u64,
    options: Options,
    target_msc: u64,
    divisor: u64,
    remainder: u64,
};

/// presentPixmap with explicit sync: the server waits on the acquire point
/// instead of the pixmap's implicit fences, and signals the release point.
/// Since version 1.4, on a server whose QueryCapabilities has syncobj.
pub fn presentPixmapSynced(
    sink: *x11.RequestSink,
    ext_opcode: u8,
    args: PixmapSyncedArgs,
) error{WriteFailed}!void {
    const msg_len =
        2 // extension and command opcodes
        + 2 // request length
        + 4 // window
        + 4 // pixmap
        + 4 // serial
        + 4 // valid (REGION, 0 = None)
        + 4 // update (REGION, 0 = None)
        + 2 // x_off
        + 2 // y_off
        + 4 // target_crtc (0 = None)
        + 4 // acquire_syncobj
        + 4 // release_syncobj
        + 8 // acquire_point
        + 8 // release_point
        + 4 // options
        + 4 // pad
        + 8 // target_msc
        + 8 // divisor
        + 8 // remainder
    ;
    var offset: usize = 0;
    try x11.writeAll(sink.writer, &offset, &[_]u8{
        ext_opcode,
        @backingInt(Opcode.pixmap_synced),
    });
    try x11.writeInt(sink.writer, &offset, u16, msg_len >> 2);
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.window));
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.pixmap));
    try x11.writeInt(sink.writer, &offset, u32, args.serial);
    try x11.writeInt(sink.writer, &offset, u32, 0); // valid = None
    try x11.writeInt(sink.writer, &offset, u32, 0); // update = None
    try x11.writeInt(sink.writer, &offset, i16, 0); // x_off
    try x11.writeInt(sink.writer, &offset, i16, 0); // y_off
    try x11.writeInt(sink.writer, &offset, u32, 0); // target_crtc = None
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.acquire_syncobj));
    try x11.writeInt(sink.writer, &offset, u32, @backingInt(args.release_syncobj));
    try x11.writeInt(sink.writer, &offset, u64, args.acquire_point);
    try x11.writeInt(sink.writer, &offset, u64, args.release_point);
    try x11.writeInt(sink.writer, &offset, u32, @bitCast(args.options));
    try x11.writeInt(sink.writer, &offset, u32, 0); // pad
    try x11.writeInt(sink.writer, &offset, u64, args.target_msc);
    try x11.writeInt(sink.writer, &offset, u64, args.divisor);
    try x11.writeInt(sink.writer, &offset, u64, args.remainder);
    std.debug.assert(offset == msg_len);
    sink.sequence +%= 1;
}

test queryCapabilities {
    var buffer: [8]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    var sink: x11.RequestSink = .{ .writer = &writer };
    try queryCapabilities(&sink, 140, 0x400002);
    try std.testing.expectEqual(1, sink.sequence);
    try std.testing.expectEqual(8, writer.end);
    try std.testing.expectEqualSlices(u8, &.{ 140, 4 }, buffer[0..2]);
    try std.testing.expectEqual(2, std.mem.readInt(u16, buffer[2..4], x11.native_endian));
    try std.testing.expectEqual(0x400002, std.mem.readInt(u32, buffer[4..8], x11.native_endian));
}

test presentPixmapSynced {
    var buffer: [88]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    var sink: x11.RequestSink = .{ .writer = &writer };
    try presentPixmapSynced(&sink, 140, .{
        .window = @fromBackingInt(0x400002),
        .pixmap = @fromBackingInt(0x200001),
        .serial = 7,
        .acquire_syncobj = @fromBackingInt(0x200003),
        .release_syncobj = @fromBackingInt(0x200004),
        .acquire_point = 0x1_0000_0005,
        .release_point = 0x1_0000_0006,
        .options = .{ .async = true },
        .target_msc = 11,
        .divisor = 12,
        .remainder = 13,
    });
    try std.testing.expectEqual(1, sink.sequence);
    try std.testing.expectEqual(88, writer.end);
    const endian = x11.native_endian;
    try std.testing.expectEqualSlices(u8, &.{ 140, 5 }, buffer[0..2]);
    try std.testing.expectEqual(22, std.mem.readInt(u16, buffer[2..4], endian));
    try std.testing.expectEqual(0x400002, std.mem.readInt(u32, buffer[4..8], endian));
    try std.testing.expectEqual(0x200001, std.mem.readInt(u32, buffer[8..12], endian));
    try std.testing.expectEqual(7, std.mem.readInt(u32, buffer[12..16], endian));
    // valid, update, the offsets and target_crtc
    try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(0)), buffer[16..32]);
    try std.testing.expectEqual(0x200003, std.mem.readInt(u32, buffer[32..36], endian));
    try std.testing.expectEqual(0x200004, std.mem.readInt(u32, buffer[36..40], endian));
    try std.testing.expectEqual(0x1_0000_0005, std.mem.readInt(u64, buffer[40..48], endian));
    try std.testing.expectEqual(0x1_0000_0006, std.mem.readInt(u64, buffer[48..56], endian));
    try std.testing.expectEqual(1, std.mem.readInt(u32, buffer[56..60], endian));
    try std.testing.expectEqual(0, std.mem.readInt(u32, buffer[60..64], endian));
    try std.testing.expectEqual(11, std.mem.readInt(u64, buffer[64..72], endian));
    try std.testing.expectEqual(12, std.mem.readInt(u64, buffer[72..80], endian));
    try std.testing.expectEqual(13, std.mem.readInt(u64, buffer[80..88], endian));
}
