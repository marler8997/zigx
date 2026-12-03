//! An example of using the "Present" extension for frame-synchronized animation.
//! Double-buffers between two pixmaps: while the compositor holds the front
//! buffer, we render into the back buffer. PresentPixmap flips them. The frame
//! loop is gated on two conditions: CompleteNotify (the previous frame has been
//! presented — vsync) and IdleNotify (the back buffer has been released by the
//! compositor and is safe to draw into). The initial render is kicked by the
//! Expose event the server sends when the window first becomes visible.

pub const std_options: std.Options = .{ .io_vtable = .threaded };

const initial_window_width = 800;
const initial_window_height = 400;

const Ids = struct {
    range: x11.IdRange,
    pub fn window(self: Ids) x11.Window {
        return self.range.addAssumeCapacity(0).window();
    }
    pub fn gc(self: Ids) x11.GraphicsContext {
        return self.range.addAssumeCapacity(1).graphicsContext();
    }
    pub fn presentPixmaps(self: Ids) [2]x11.Pixmap {
        return .{
            self.range.addAssumeCapacity(2).pixmap(),
            self.range.addAssumeCapacity(3).pixmap(),
        };
    }
    pub fn presentEventId(self: Ids) u32 {
        return @backingInt(self.range.addAssumeCapacity(4));
    }
    const needed_capacity = 5;
};

const Key = enum {
    zoom_in, // + or =
    zoom_out, // -
    pub fn fromSym(sym: x11.charset.Combined) ?Key {
        return switch (sym) {
            .latin_plus_sign, .latin_equals_sign => .zoom_in,
            .latin_minus_sign => .zoom_out,
            else => null,
        };
    }
};

const bg_rgb: u24 = 0x1a1a1a;

const Root = struct {
    window: x11.Window,
    visual: x11.Visual,
    depth: x11.Depth,
};

pub fn main(init: std.process.Init.Minimal) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    const stream: std.Io.net.Stream, const ids: Ids, const keyrange: x11.KeycodeRange, const root: Root = blk: {
        var read_buffer: [1000]u8 = undefined;
        var socket_reader, const used_auth = try x11.draft.connect(io, .init(init.environ), .init(init.environ), &read_buffer);
        errdefer x11.disconnect(io, socket_reader.stream);
        _ = used_auth;
        const setup = x11.readSetupSuccess(&socket_reader.interface) catch |err| switch (err) {
            error.ReadFailed => return socket_reader.err.?,
            error.EndOfStream, error.Protocol => |e| return e,
        };
        std.log.info("setup reply {f}", .{setup});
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
        const id_range = try x11.IdRange.init(setup.resource_id_base, setup.resource_id_mask);
        if (id_range.capacity() < Ids.needed_capacity) {
            std.log.err("X server id range capacity {} is less than needed {}", .{ id_range.capacity(), Ids.needed_capacity });
            std.process.exit(0xff);
        }
        break :blk .{
            socket_reader.stream,
            .{ .range = id_range },
            try .init(setup.min_keycode, setup.max_keycode),
            .{
                .window = screen.root,
                .visual = screen.root_visual,
                .depth = x11.Depth.init(screen.root_depth) orelse std.debug.panic(
                    "unsupported depth {}",
                    .{screen.root_depth},
                ),
            },
        };
    };
    defer x11.disconnect(io, stream);

    var write_buffer: [1000]u8 = undefined;
    var read_buffer: [1000]u8 = undefined;
    var socket_writer = stream.writer(io, &write_buffer);
    var socket_reader = stream.reader(io, &read_buffer);
    var sink: x11.RequestSink = .{ .writer = &socket_writer.interface };
    var source: x11.Source = .initAfterSetup(&socket_reader.interface);
    run(io, ids, &root, &sink, &source, keyrange) catch |err| switch (err) {
        error.WriteFailed => |e| return x11.onWriteError(e, socket_writer.err.?),
        error.ReadFailed, error.EndOfStream, error.Protocol => |e| return source.onReadError(e, socket_reader.err),
        error.UnexpectedMessage => |e| return e,
    };
}

fn run(
    io: std.Io,
    ids: Ids,
    root: *const Root,
    sink: *x11.RequestSink,
    source: *x11.Source,
    keyrange: x11.KeycodeRange,
) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!void {
    var keycode_map: [std.math.maxInt(u8)]?Key = @splat(null);

    {
        var it = try x11.synchronousGetKeyboardMapping(sink, source, keyrange);
        for (keyrange.min..@as(usize, keyrange.max) + 1) |keycode| {
            for (try it.readSyms(source)) |sym| {
                if (Key.fromSym(sym)) |key| {
                    keycode_map[keycode] = key;
                }
            }
        }
    }
    const present_ext = try x11.draft.synchronousQueryExtension(source, sink, x11.present.name) orelse {
        std.log.err("Present extension not available", .{});
        std.process.exit(0xff);
    };

    var window_width: u16 = initial_window_width;
    var window_height: u16 = initial_window_height;

    try sink.CreateWindow(.{
        .window_id = ids.window(),
        .parent_window_id = root.window,
        .depth = 0, // we don't care, just inherit from the parent
        .x = 0,
        .y = 0,
        .width = initial_window_width,
        .height = initial_window_height,
        .border_width = 0, // TODO: what is this?
        .class = .input_output,
        .visual_id = root.visual,
    }, .{
        .bg_pixel = bg_rgb,
        .bit_gravity = .north_west,
        .event_mask = .{ .KeyPress = 1, .Exposure = 1, .StructureNotify = 1 },
    });

    try sink.CreateGc(
        ids.gc(),
        ids.window().drawable(),
        .{
            .background = bg_rgb,
            .foreground = 0xcccccc,
        },
    );

    const font_dims: FrameTimeGraph.FontDims = blk: {
        try sink.QueryTextExtents(ids.gc().fontable(), .initComptime(&[_]u16{'m'}));
        try sink.writer.flush();
        const reply = while (true) switch (try source.readSynchronousReplyOrEvent(sink.sequence)) {
            .reply => |reply| break reply,
            .event => |kind| switch (kind) {
                // some servers send ConfigureNotify as soon as the window is created
                .ConfigureNotify => {
                    const event = try source.read2(.ConfigureNotify);
                    window_width = event.width;
                    window_height = event.height;
                },
                else => try source.rejectEvent(kind),
            },
        };
        const extents, _ = try source.readReplyFull(reply, .QueryTextExtents);
        std.log.info("text extents: {}", .{extents});
        break :blk .{
            .width = @intCast(extents.overall_width),
            .font_ascent = extents.font_ascent,
            .font_descent = @intCast(extents.font_descent),
        };
    };

    var presenter: x11.Presenter = .{
        .opcode_base = present_ext.opcode_base,
        .depth = root.depth,
        .window_id = ids.window(),
        .event_id = ids.presentEventId(),
        .pixmaps = ids.presentPixmaps(),
    };
    try presenter.init(sink, window_width, window_height);

    try sink.MapWindow(ids.window());

    var frame_time_graph: FrameTimeGraph = .{ .font_dims = font_dims };
    var exposed = false;

    while (true) {
        try sink.writer.flush();
        const msg_kind = try source.readKind();

        switch (msg_kind) {
            .Expose => {
                _ = try source.read2(.Expose);
                exposed = true;
            },
            .KeyPress => {
                const event = try source.read2(.KeyPress);
                if (keycode_map[event.keycode]) |key| switch (key) {
                    .zoom_in => frame_time_graph.max_ms = @max(1.0, frame_time_graph.max_ms / 2.0),
                    .zoom_out => frame_time_graph.max_ms *= 2.0,
                };
            },
            .KeyRelease => _ = try source.read2(.KeyRelease),
            .GenericEvent => {
                const event = try source.read2(.GenericEvent);
                if (event.isPresentCompleteNotify(presenter.opcode_base)) {
                    const complete = try source.read3Full(.present_CompleteNotify);
                    if (!try presenter.handleCompleteNotify(
                        complete,
                    )) std.debug.panic("unexpected {}", .{complete});
                } else if (event.isPresentIdleNotify(presenter.opcode_base)) {
                    const idle = try source.read3Full(.present_IdleNotify);
                    if (!try presenter.handleIdleNotify(
                        idle,
                    )) std.debug.panic("unexpected {}", .{idle});
                } else std.debug.panic("unexpected {}", .{event});
            },
            .ConfigureNotify => {
                const event = try source.read2(.ConfigureNotify);
                if (event.width != window_width or event.height != window_height) {
                    window_width = event.width;
                    window_height = event.height;
                    try presenter.resize(sink, window_width, window_height);
                }
            },
            // StructureNotify events:
            .DestroyNotify,
            .UnmapNotify,
            .MapNotify,
            .ReparentNotify,
            .GravityNotify,
            .CirculateNotify,
            // Sent to all clients regardless of event mask:
            .MappingNotify,
            => try source.discardRemaining(),
            else => std.debug.panic("unexpected message {f}", .{source.readFmtDropError()}),
        }

        if (exposed) if (presenter.beginFrame()) |pixmap| {
            try sink.ChangeGc(ids.gc(), .{ .foreground = bg_rgb });
            try sink.PolyFillRectangle(pixmap.drawable(), ids.gc(), .initAssume(&.{.{
                .x = 0,
                .y = 0,
                .width = window_width,
                .height = window_height,
            }}));
            frame_time_graph.writeRender(
                io,
                sink,
                pixmap.drawable(),
                ids.gc(),
                window_width,
                window_height,
            ) catch |err| switch (err) {
                error.WriteFailed => return error.WriteFailed,
                error.TextTooLong => @panic("todo: handle longer text"),
            };
            try presenter.endFrame(sink);
        };
    }
}

const std = @import("std");
const x11 = @import("x11");
const FrameTimeGraph = @import("FrameTimeGraph.zig");
