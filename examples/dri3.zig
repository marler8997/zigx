//! Prints the server's DRI3 version and the format modifiers it takes
//! dma-bufs of the root window's depth with.
const std = @import("std");
const x11 = @import("x11");

pub const std_options: std.Options = .{ .io_vtable = .threaded };

pub const log_level = std.log.Level.info;

pub fn main(init: std.process.Init.Minimal) !void {
    var threaded: std.Io.Threaded = .init(.failing, .{ .environ = init.environ });
    defer threaded.deinit();
    const io = threaded.io();
    const stream: std.Io.net.Stream, const root: x11.Window, const depth: u8 = blk: {
        var read_buffer: [1000]u8 = undefined;
        var socket_reader, const used_auth = try x11.draft.connect(
            io,
            .init(init.environ),
            .init(init.environ),
            &read_buffer,
        );
        errdefer x11.disconnect(io, socket_reader.stream);
        _ = used_auth;
        const setup = x11.readSetupSuccess(&socket_reader.interface) catch |err| switch (err) {
            error.ReadFailed => return socket_reader.err.?,
            error.EndOfStream, error.Protocol => |e| return e,
        };
        var source: x11.Source = .initFinishSetup(&socket_reader.interface, &setup);
        const screen = screen_blk: {
            var setup_reader: x11.SetupReader = .init(&setup);
            const first_screen: x11.ScreenHeader = while (setup_reader.next(&source) catch |err| switch (err) {
                error.ReadFailed => return socket_reader.err.?,
                error.EndOfStream, error.Protocol => |e| return e,
            }) |item| switch (item) {
                .screen => |s| break s.header,
                else => {},
            } else {
                std.log.err("no screen?", .{});
                std.process.exit(0xff);
            };
            setup_reader.discardRemaining(&source) catch |err| switch (err) {
                error.ReadFailed => return socket_reader.err.?,
                error.EndOfStream => |e| return e,
            };
            break :screen_blk first_screen;
        };
        break :blk .{ socket_reader.stream, screen.root, screen.root_depth };
    };
    defer x11.disconnect(io, stream);

    var write_buffer: [1000]u8 = undefined;
    var read_buffer: [1000]u8 = undefined;
    var socket_writer = stream.writer(io, &write_buffer);
    var socket_reader = stream.reader(io, &read_buffer);
    var sink: x11.RequestSink = .{ .writer = &socket_writer.interface };
    var source: x11.Source = .initAfterSetup(&socket_reader.interface);

    queryDri3(&sink, &source, root, depth) catch |err| switch (err) {
        error.WriteFailed => |e| return x11.onWriteError(e, socket_writer.err.?),
        error.ReadFailed => return socket_reader.err.?,
        error.EndOfStream, error.Protocol, error.UnexpectedMessage => |e| return e,
    };
}

fn queryDri3(
    sink: *x11.RequestSink,
    source: *x11.Source,
    root: x11.Window,
    depth: u8,
) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!void {
    const dri3 = try x11.draft.synchronousQueryExtension(source, sink, x11.dri3.name) orelse {
        // Xvfb, for one
        std.log.info("the server has no DRI3", .{});
        return;
    };

    try x11.dri3.queryVersion(sink, dri3.opcode_base, 1, 2);
    try sink.writer.flush();
    const reply, _ = try source.readSynchronousReplyFull(sink.sequence, .dri3_QueryVersion);
    const version: x11.dri3.Version = .{ .major = reply.major, .minor = reply.minor };
    std.log.info("DRI3 {d}.{d}", .{ version.major, version.minor });
    if (!version.atLeast(x11.dri3.modifiers_version)) {
        std.log.info("modifiers need DRI3 1.2", .{});
        return;
    }

    try x11.dri3.getSupportedModifiers(sink, dri3.opcode_base, root, depth, 32);
    try sink.writer.flush();
    const modifiers, _ = try source.readSynchronousReplyHeader(
        sink.sequence,
        .dri3_GetSupportedModifiers,
    );
    try source.requireReplyExact(
        (@as(u35, modifiers.window_modifier_count) + modifiers.screen_modifier_count) * 8,
    );
    std.log.info("{d} window modifiers at depth {d}:", .{ modifiers.window_modifier_count, depth });
    for (0..modifiers.window_modifier_count) |_| {
        std.log.info("  0x{x:0>16}", .{try source.takeReplyInt(u64)});
    }
    std.log.info("{d} screen modifiers:", .{modifiers.screen_modifier_count});
    for (0..modifiers.screen_modifier_count) |_| {
        std.log.info("  0x{x:0>16}", .{try source.takeReplyInt(u64)});
    }
}
