pub const std_options: std.Options = .{ .io_vtable = .threaded };

// A working example to test various parts of the API
const builtin = @import("builtin");
const std = @import("std");
const x11 = @import("x11");

const Endian = std.builtin.Endian;

var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
const allocator = arena.allocator();

const window_width = 400;
const window_height = 400;

pub const Ids = struct {
    range: x11.IdRange,
    pub fn window(self: Ids) x11.Window {
        return self.range.addAssumeCapacity(0).window();
    }
    pub fn bg_gc(self: Ids) x11.GraphicsContext {
        return self.range.addAssumeCapacity(1).graphicsContext();
    }
    pub fn fg_gc(self: Ids) x11.GraphicsContext {
        return self.range.addAssumeCapacity(2).graphicsContext();
    }
    pub fn pixmap(self: Ids) x11.Pixmap {
        return self.range.addAssumeCapacity(3).pixmap();
    }
    // For the X Render extension part of this example
    pub fn picture_root(self: Ids) x11.render.Picture {
        return self.range.addAssumeCapacity(4).picture();
    }
    pub fn picture_window(self: Ids) x11.render.Picture {
        return self.range.addAssumeCapacity(5).picture();
    }
    pub fn solid_blue(self: Ids) x11.render.Picture {
        return self.range.addAssumeCapacity(6).picture();
    }
    // For the MIT-SHM extension part of this example
    pub fn shm_seg(self: Ids) x11.shm.Seg {
        return self.range.addAssumeCapacity(7).shmSeg();
    }
    const needed_capacity = 8;
};

// ZFormat
// depth:
//     bits-per-pixel: 1, 4, 8, 16, 24, 32
//         bpp can be larger than depth, when it is, the
//         least significant bits hold the pixmap data
//         when bpp is 4, order of nibbles in the bytes is the
//         same as the image "byte-order"
//     scanline-pad: 8, 16, 32
const ImageFormat = struct {
    endian: Endian,
    depth: x11.Depth,
    bits_per_pixel: u8,
    scanline_pad: x11.ScanlinePad,
};
fn getImageFormat(
    endian: Endian,
    formats: []const x11.Format,
    root_depth: x11.Depth,
) !ImageFormat {
    var opt_match_index: ?usize = null;
    for (formats, 0..) |format, i| {
        const format_depth = x11.Depth.init(format.depth) orelse std.debug.panic(
            "format {} has invalid depth {}",
            .{ i, format.depth },
        );
        if (format_depth == root_depth) {
            if (opt_match_index) |_|
                return error.MultiplePixmapFormatsSameDepth;
            opt_match_index = i;
        }
    }
    const match_index = opt_match_index orelse
        return error.MissingPixmapFormat;
    return ImageFormat{
        .endian = endian,
        .depth = root_depth,
        .bits_per_pixel = formats[match_index].bits_per_pixel,
        .scanline_pad = x11.ScanlinePad.fromByte(formats[match_index].scanline_pad) orelse std.debug.panic(
            "invalid scanline pad {}",
            .{formats[match_index].scanline_pad},
        ),
    };
}

pub fn main(init: std.process.Init.Minimal) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    var read_buffer: [1000]u8 = undefined;
    var socket_reader, const used_auth = try x11.draft.connect(io, .init(init.environ), .init(init.environ), &read_buffer);
    defer x11.disconnect(io, socket_reader.stream);
    _ = used_auth;
    const setup = x11.readSetupSuccess(&socket_reader.interface) catch |err| switch (err) {
        error.ReadFailed => return socket_reader.err.?,
        error.EndOfStream, error.Protocol => |e| return e,
    };
    var source: x11.Source = .initFinishSetup(&socket_reader.interface, &setup);
    std.log.info("setup reply {f}", .{setup});
    const screen, const image_format = blk: {
        const image_endian: Endian = switch (setup.image_byte_order) {
            .lsb_first => .little,
            .msb_first => .big,
            else => |order| {
                std.log.err("unknown image-byte-order {}", .{order});
                std.process.exit(0xff);
            },
        };

        var formats_buf: [std.math.maxInt(u8)]x11.Format = undefined;
        const formats = formats_buf[0..setup.format_count];
        var first_screen: ?x11.ScreenHeader = null;
        var setup_reader: x11.SetupReader = .init(&setup);
        while (try setup_reader.next(&source)) |item| switch (item) {
            .vendor => |vendor| {
                // if info logging is off this reads nothing, next() discards the vendor string
                var used = false;
                std.log.info("vendor '{f}'", .{source.fmtReplyData(vendor.len, &used)});
            },
            .format => |f| {
                formats[f.index] = f.format;
                std.log.info(
                    "format[{}] depth={} bpp={} scanlinepad={}",
                    .{ f.index, f.format.depth, f.format.bits_per_pixel, f.format.scanline_pad },
                );
            },
            .screen => |s| {
                std.log.info("screen {} | {}", .{ s.index, s.header });
                if (s.index == 0) first_screen = s.header;
            },
            .depth => |d| std.log.info("screen {} | depth {} | {}", .{ d.screen_index, d.index, d.header }),
            .visual => {},
        };
        try setup_reader.discardRemaining(&source);

        const screen = first_screen orelse {
            std.log.err("no screen?", .{});
            std.process.exit(0xff);
        };

        break :blk .{
            screen,
            getImageFormat(
                image_endian,
                formats,
                x11.Depth.init(screen.root_depth) orelse std.debug.panic("screen has invalid depth {}", .{screen.root_depth}),
            ) catch |err| {
                std.log.err("can't resolve root depth {} format: {s}", .{ screen.root_depth, @errorName(err) });
                std.process.exit(0xff);
            },
        };
    };

    var write_buffer: [1000]u8 = undefined;
    var socket_writer = socket_reader.stream.writer(io, &write_buffer);
    var sink: x11.RequestSink = .{ .writer = &socket_writer.interface };

    const id_range = try x11.IdRange.init(setup.resource_id_base, setup.resource_id_mask);
    if (id_range.capacity() < Ids.needed_capacity) {
        std.log.err("X server id range capacity {} is less than needed {}", .{ id_range.capacity(), Ids.needed_capacity });
        std.process.exit(0xff);
    }
    const ids = Ids{ .range = id_range };
    const depth = x11.Depth.init(screen.root_depth) orelse std.debug.panic(
        "unsupported depth {}",
        .{screen.root_depth},
    );
    run(&sink, &source, socket_reader.stream.socket.handle, ids, depth, image_format, screen) catch |err| switch (err) {
        error.WriteFailed => |e| return x11.onWriteError(e, socket_writer.err.?),
        error.ReadFailed, error.EndOfStream, error.Protocol => |e| return source.onReadError(e, socket_reader.err),
        error.UnexpectedMessage => |e| return e,
    };
}

fn run(
    sink: *x11.RequestSink,
    source: *x11.Source,
    socket: std.posix.fd_t,
    ids: Ids,
    depth: x11.Depth,
    image_format: ImageFormat,
    screen: x11.ScreenHeader,
) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!void {
    try sink.CreateWindow(.{
        .window_id = ids.window(),
        .parent_window_id = screen.root,
        .depth = 0, // we don't care, just inherit from the parent
        .x = 0,
        .y = 0,
        .width = window_width,
        .height = window_height,
        .border_width = 0, // TODO: what is this?
        .class = .input_output,
        .visual_id = screen.root_visual,
    }, .{
        .bg_pixel = depth.rgbFrom24(0xbbccdd),
        .bit_gravity = .north_west,
        .event_mask = .{
            .KeymapState = 1,
            .Exposure = 1,
            .StructureNotify = 1,
        },
    });

    // Set the window name
    const window_name = "ZigX Test Example";
    try sink.ChangeProperty(
        .replace,
        ids.window(),
        .WM_NAME,
        .STRING,
        u8,
        .initComptime(window_name),
    );

    // Test `get_property` by retrieving the property we just set
    try sink.GetProperty(ids.window(), .{
        .property = .WM_NAME,
        .type = .STRING,
        .offset = 0,
        .len = 64,
        .delete = false,
    });
    try sink.writer.flush();
    {
        const prop, const format = try source.readReplyHeader(try readReply(source, sink.sequence), .GetProperty);
        std.debug.assert(format == 8);
        const value_len = prop.value_size_in_format_units;
        const pad_len = x11.pad4Len(@truncate(value_len));
        try source.requireReplyExact(value_len + pad_len);
        std.debug.assert(prop.value_size_in_format_units == window_name.len);
        var buf: [window_name.len]u8 = undefined;
        try source.readReply(&buf);
        std.debug.assert(std.mem.eql(u8, &buf, window_name));
        try source.replyDiscard(pad_len);
    }

    // Test `query_tree` by finding our own window in the list of children of the root window
    try sink.QueryTree(screen.root);
    try sink.writer.flush();
    {
        const tree, _ = try source.readReplyHeader(try readReply(source, sink.sequence), .QueryTree);
        std.log.info("root window count={}", .{tree.window_count});
        try source.requireReplyExact(tree.window_count * 4);
        var found_window: bool = false;
        for (0..tree.window_count) |_| {
            const child: x11.Window = .fromInt(try source.takeReplyInt(u32));
            if (child == ids.window()) {
                found_window = true;
            }
        }
        if (!found_window) std.debug.panic(
            "our window {} was not in the tree",
            .{@backingInt(ids.window())},
        );
    }

    try sink.GetWindowAttributes(ids.window());
    try sink.writer.flush();
    {
        const attributes, _ = try source.readReplyFull(
            try readReply(source, sink.sequence),
            .GetWindowAttributes,
        );
        std.log.info("window attributes: {}", .{attributes});
        if (attributes.map_state != .unmapped) std.debug.panic(
            "our unmapped window has map state {}",
            .{attributes.map_state},
        );
        if (attributes.class != .input_output) std.debug.panic(
            "our window has class {}",
            .{attributes.class},
        );
        const expected_mask: x11.EventMask = .{ .KeymapState = 1, .Exposure = 1, .StructureNotify = 1 };
        if (attributes.your_event_mask != expected_mask) std.debug.panic(
            "our window has event mask {}, expected {}",
            .{ attributes.your_event_mask, expected_mask },
        );
    }

    try sink.GetGeometry(ids.window().drawable());
    try sink.writer.flush();
    {
        const geometry, const window_depth = try source.readReplyFull(
            try readReply(source, sink.sequence),
            .GetGeometry,
        );
        std.log.info("window geometry: {} depth {}", .{ geometry, window_depth });
        if (geometry.root != screen.root or geometry.width != window_width or
            geometry.height != window_height or window_depth != screen.root_depth)
        {
            std.debug.panic("our window's geometry is {} with depth {}", .{ geometry, window_depth });
        }
    }

    // test creating/freeing GCs
    for (0..3) |_| {
        try sink.CreateGc(
            ids.bg_gc(),
            ids.window().drawable(),
            .{ .foreground = screen.black_pixel },
        );
        try sink.writer.flush();
        try sink.FreeGc(ids.bg_gc());
        try sink.writer.flush();
    }

    try sink.CreateGc(
        ids.bg_gc(),
        ids.window().drawable(),
        .{ .foreground = screen.black_pixel },
    );
    try sink.CreateGc(
        ids.fg_gc(),
        ids.window().drawable(),
        .{
            .background = screen.black_pixel,
            .foreground = depth.rgbFrom24(0xffaadd),
            // prevent NoExposure events when we send CopyArea
            .graphics_exposures = false,
        },
    );

    const font_dims: FontDims = blk: {
        try sink.QueryTextExtents(ids.fg_gc().fontable(), .initComptime(&[_]u16{'m'}));
        try sink.writer.flush();
        const extents, _ = try source.readReplyFull(try readReply(source, sink.sequence), .QueryTextExtents);
        std.log.info("text extents: {}", .{extents});
        break :blk .{
            .width = @intCast(extents.overall_width),
            .height = @intCast(extents.font_ascent + extents.font_descent),
            .font_left = @intCast(extents.overall_left),
            .font_ascent = extents.font_ascent,
        };
    };

    var maybe_picture_format: ?x11.render.PictureFormatInfo = null;

    const opt_composite_ext = try queryExtension(source, sink, x11.composite.name);
    if (opt_composite_ext) |composite_ext| {
        const latest_version = try queryExtensionVersions(.composite, sink, source, composite_ext.opcode_base);
        _ = latest_version;
    }

    const opt_render_ext = try queryExtension(source, sink, x11.render.name);
    if (opt_render_ext) |render_ext| {
        const latest_version = try queryExtensionVersions(.render, sink, source, render_ext.opcode_base);
        if (latest_version.major != 0) @panic("untested render extension major version");
        // TODO: actually use the version for now we're just verifying the version
        //       is the oldest one that's been tested to work
        const oldest_known_working_version_minor = 10;
        if (latest_version.minor < oldest_known_working_version_minor) @panic(
            "untested render extension version, update code and test this older version",
        );

        // Find some compatible picture formats for use with the X Render extension. We want
        // to find a 24-bit depth format for use with the root and our window.
        try x11.render.QueryPictFormats(sink, render_ext.opcode_base);
        try sink.writer.flush();
        const result, _ = try source.readReplyHeader(try readReply(source, sink.sequence), .render_QueryPictFormats);
        std.log.info(
            "RENDER extension: pict formats num_formats={} num_screens={} num_depths={} num_visuals={}",
            .{
                result.num_formats,
                result.num_screens,
                result.num_depths,
                result.num_visuals,
            },
        );

        for (0..result.num_formats) |format_index| {
            var format: x11.render.PictureFormatInfo = undefined;
            try source.readReply(std.mem.asBytes(&format));
            std.log.info("RENDER extension: PictFormat[{}] {f}", .{ format_index, format });
            // TODO: use more than just the depth to match a format
            if (format.depth == screen.root_depth) {
                if (maybe_picture_format == null) {
                    maybe_picture_format = format;
                }
            }
        }
        // NOTE: there is stil two more lists we could read
        try source.replyDiscard(source.replyRemainingSize());

        if (maybe_picture_format) |format| {
            std.log.info("using format {f}", .{format});
        } else {
            std.log.info("no format that matches depth {}", .{screen.root_depth});
        }
    }

    if (maybe_picture_format) |picture_format| {
        // We need to create a picture for every drawable that we want to use with the X
        // Render extension
        // =============================================================================
        //
        // Create a picture for the root window that we will copy from in this example
        try x11.render.CreatePicture(
            sink,
            opt_render_ext.?.opcode_base,
            ids.picture_root(),
            screen.root.drawable(),
            picture_format.id,
            .{
                // We want to include (`.include_inferiors`) and sub-windows when we
                // copy from the root window. Otherwise, by default, the root window
                // would be clipped (`.clip_by_children`) by any sub-window on top.
                .subwindow_mode = .include_inferiors,
            },
        );

        // Create a picture for the our window that we can copy and composite things onto
        try x11.render.CreatePicture(
            sink,
            opt_render_ext.?.opcode_base,
            ids.picture_window(),
            ids.window().drawable(),
            picture_format.id,
            .{ .subwindow_mode = .include_inferiors },
        );
    }

    const opt_shape_ext = try queryExtension(source, sink, x11.shape.name);
    if (opt_shape_ext) |shape_ext| {
        try x11.shape.QueryVersion(sink, shape_ext.opcode_base);
        try sink.writer.flush();
        try sink.writer.flush();
        const version, _ = try source.readReplyFull(try readReply(source, sink.sequence), .shape_QueryVersion);
        std.log.info("SHAPE version {}.{}", .{ version.major, version.minor });
        if (version.major != 1) std.debug.panic("unsupported SHAPE version {}", .{version.major});
    }

    const opt_test_ext = try queryExtension(source, sink, x11.tst.name);
    if (opt_test_ext) |tst_ext| {
        const latest_version = try queryExtensionVersions(.tst, sink, source, tst_ext.opcode_base);
        if (latest_version.major != 2) @panic("untested XTEST version");
        if (latest_version.minor < 2) @panic("untested XTEST version");
    }

    const opt_shm = try setupShm(sink, source, socket, ids, image_format);

    try sink.MapWindow(ids.window());

    // Send a fake mouse left-click event
    if (opt_test_ext) |test_ext| {
        std.log.info("sending fake button press/release...", .{});
        try x11.tst.request.FakeInput(sink, test_ext.opcode_base, .{
            .button_press = .{
                .event_type = x11.tst.FakeEventType.button_press,
                .detail = 1,
                .delay_ms = 0,
                .device_id = null,
            },
        });
        try x11.tst.request.FakeInput(sink, test_ext.opcode_base, .{
            .button_press = .{
                .event_type = x11.tst.FakeEventType.button_release,
                .detail = 1,
                .delay_ms = 0,
                .device_id = null,
            },
        });
        try sink.writer.flush();
    }

    // This will probably happen by default when you `map_window` (I'm guessing it
    // depends on your window manager) but we can be extra annoying and always bring
    // the window to the front (just testing this request out).
    try sink.ConfigureWindow(ids.window(), .{
        .stack_mode = .above,
    });

    var maybe_get_img_sequence: ?u16 = null;
    var maybe_get_shm_img_sequence: ?u16 = null;
    var shm_completion_count: u32 = 0;

    while (true) {
        try sink.writer.flush();
        const msg_kind = try source.readKind();
        switch (msg_kind) {
            .Reply => {
                const reply = try source.read2(.Reply);
                if (maybe_get_img_sequence) |s| {
                    if (s == reply.sequence) {
                        try checkTestImageIsDrawnToWindow(source, reply, image_format);
                        maybe_get_img_sequence = null;
                    }
                }
                if (maybe_get_shm_img_sequence) |s| {
                    if (s == reply.sequence) {
                        // the server finished the ShmPutImage before it read the window
                        if (shm_completion_count == 0) @panic("got GetImage reply before the MIT-SHM Completion event");
                        try checkTestImageIsDrawnToWindow(source, reply, image_format);
                        std.log.info("MIT-SHM test image verified", .{});
                        maybe_get_shm_img_sequence = null;
                    }
                }
                const remaining = source.replyRemainingSize();
                if (remaining != 0) {
                    std.debug.panic("unhandled Reply {f}", .{source.readFmtDropError()});
                }
            },
            .KeymapNotify => {
                const notify = try source.read2(.KeymapNotify);
                std.log.info("{}", .{notify});
            },
            .Expose => {
                const expose = try source.read2(.Expose);
                std.log.info("{}", .{expose});
                try render(
                    sink,
                    depth,
                    image_format,
                    ids,
                    font_dims,
                    opt_render_ext,
                    opt_shm,
                );
                if (maybe_get_img_sequence == null) {
                    try sink.GetImage(.{
                        .format = .z_pixmap,
                        .drawable = ids.window().drawable(),
                        // Coords match where we drew the test image
                        .x = 100,
                        .y = 20,
                        .width = test_image.width,
                        .height = test_image.height,
                        .plane_mask = 0xffffffff,
                    });
                    maybe_get_img_sequence = sink.sequence;
                }
                if (opt_shm != null and maybe_get_shm_img_sequence == null) {
                    try sink.GetImage(.{
                        .format = .z_pixmap,
                        .drawable = ids.window().drawable(),
                        // Coords match where we drew the MIT-SHM test image
                        .x = shm_test_image_pos.x,
                        .y = shm_test_image_pos.y,
                        .width = test_image.width,
                        .height = test_image.height,
                        .plane_mask = 0xffffffff,
                    });
                    maybe_get_shm_img_sequence = sink.sequence;
                }
            },
            .DestroyNotify,
            .UnmapNotify,
            .MapNotify,
            .ReparentNotify,
            .ConfigureNotify,
            .MappingNotify,
            => {
                var maybe_read_error: ?x11.ReadError = null;
                std.log.info("X11 {f}", .{source.readFmt(&maybe_read_error)});
                if (maybe_read_error) |e| return e;
                // ensures we still discard the rest of the message if logging is disabled
                try source.discardRemaining();
            },
            .ExtensionEvent => {
                const event = try source.read2(.ExtensionEvent);
                const shm = opt_shm orelse std.debug.panic("unexpected extension event {}", .{event});
                const completion = x11.shm.Completion.fromEvent(&event, shm.event_base) orelse
                    std.debug.panic("unexpected extension event {}", .{event});
                std.debug.assert(completion.seg == ids.shm_seg());
                std.debug.assert(completion.drawable == ids.window().drawable());
                std.debug.assert(completion.offset == 0);
                std.log.info("MIT-SHM PutImage completed", .{});
                shm_completion_count += 1;
            },
            else => std.debug.panic("unexpected X11 {f}", .{source.readFmtDropError()}),
        }
    }
}

/// Reads the reply to a synchronous request. Some servers send ConfigureNotify as soon
/// as the window is created, we log it like the main loop does.
fn readReply(
    source: *x11.Source,
    sequence: u16,
) error{ ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!x11.servermsg.Reply {
    while (true) switch (try source.readSynchronousReplyOrEvent(sequence)) {
        .reply => |reply| return reply,
        .event => |kind| switch (kind) {
            .ConfigureNotify => {
                var maybe_read_error: ?x11.ReadError = null;
                std.log.info("X11 {f}", .{source.readFmt(&maybe_read_error)});
                if (maybe_read_error) |e| return e;
                // ensures we still discard the rest of the message if logging is disabled
                try source.discardRemaining();
            },
            else => try source.rejectEvent(kind),
        },
    };
}

fn queryExtension(
    source: *x11.Source,
    sink: *x11.RequestSink,
    name: x11.Slice(u16, [*]const u8),
) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!?x11.Extension {
    try sink.QueryExtension(name);
    try sink.writer.flush();
    const extension, _ = try source.readReplyFull(try readReply(source, sink.sequence), .QueryExtension);
    const result: ?x11.Extension = try .init(extension);
    std.log.info("extension '{s}': {?}", .{ name.nativeSlice(), result });
    return result;
}

fn queryExtensionVersions(
    comptime extension: enum { render, composite, tst },
    sink: *x11.RequestSink,
    source: *x11.Source,
    opcode_base: u8,
) !struct { major: u32, minor: u32 } {
    // this should query all available versions
    var wanted_version_major: u32 = 0;
    while (true) : (wanted_version_major += 1) {
        var wanted_version_minor: u32 = 0;
        while (true) : (wanted_version_minor += 1) {
            try @field(x11, @tagName(extension)).request.QueryVersion(
                sink,
                opcode_base,
                @intCast(wanted_version_major),
                @intCast(wanted_version_minor),
            );

            try sink.writer.flush();
            const version, const flexible = try source.readReplyFull(try readReply(source, sink.sequence), switch (extension) {
                .composite => .composite_QueryVersion,
                .render => .render_QueryVersion,
                .tst => .tst_GetVersion,
            });
            const actual_major = if (@hasField(@TypeOf(version), "major")) version.major else flexible;
            std.log.info("{f} wanted {}.{} got {}.{}", .{
                @field(x11, @tagName(extension)).name,
                wanted_version_major,
                wanted_version_minor,
                actual_major,
                version.minor,
            });
            if (wanted_version_major > actual_major) return .{
                .major = actual_major,
                .minor = version.minor,
            };
            // skips unnecessary major version checks
            if (wanted_version_major < actual_major) {
                wanted_version_major = actual_major - 1;
                break;
            }
            if (wanted_version_minor > version.minor) break;
            // skips unnecessary minor version checks
            if (wanted_version_minor < version.minor) {
                wanted_version_minor = version.minor;
            }
        }
    }
}

const test_image = struct {
    pub const width = 15;
    pub const height = 15;
};

const FontDims = struct {
    width: u8,
    height: u8,
    font_left: i16, // pixels to the left of the text basepoint
    font_ascent: i16, // pixels up from the text basepoint to the top of the text
};

fn render(
    sink: *x11.RequestSink,
    depth: x11.Depth,
    image_format: ImageFormat,
    ids: Ids,
    font_dims: FontDims,
    opt_render_ext: ?x11.Extension,
    opt_shm: ?Shm,
) !void {
    try sink.PolyFillRectangle(
        ids.window().drawable(),
        ids.bg_gc(),
        .initComptime(&[_]x11.Rectangle{
            .{ .x = 100, .y = 100, .width = 200, .height = 200 },
        }),
    );
    try sink.ClearArea(ids.window(), .{
        .x = 150,
        .y = 150,
        .width = 100,
        .height = 100,
    }, .{ .exposures = false });
    try sink.ChangeGc(ids.fg_gc(), .{
        .foreground = depth.rgbFrom24(0xffaadd),
    });

    {
        const text = "ImageText8";
        const text_width = font_dims.width * text.len;
        try sink.ImageText8(
            ids.window().drawable(),
            ids.fg_gc(),
            .{
                .x = @divTrunc((window_width - @as(i16, @intCast(text_width))), 2) + font_dims.font_left,
                .y = @divTrunc((window_height - @as(i16, @intCast(font_dims.height))), 2) + font_dims.font_ascent,
            },
            .initComptime(text),
        );
    }

    {
        const text: []const u8 = "PolyText8";
        const text_width = font_dims.width * text.len;
        try sink.PolyText8(
            ids.window().drawable(),
            ids.fg_gc(),
            .{
                .x = @divTrunc((window_width - @as(i16, @intCast(text_width))), 2) + font_dims.font_left,
                .y = @divTrunc((window_height - @as(i16, @intCast(font_dims.height))), 2) + font_dims.font_ascent + font_dims.height + 1,
            },
            &[_]x11.TextItem8{
                .{ .text_element = .{ .delta = 0, .string = .initComptime(text) } },
            },
        );
    }
    try sink.ChangeGc(ids.fg_gc(), .{
        .foreground = depth.rgbFrom24(0x00ff00),
    });
    try sink.PolyFillRectangle(
        ids.window().drawable(),
        ids.fg_gc(),
        .initComptime(&[_]x11.Rectangle{
            .{ .x = 20, .y = 20, .width = 15, .height = 15 },
            .{ .x = 40, .y = 20, .width = 15, .height = 15 },
        }),
    );
    try sink.ChangeGc(ids.fg_gc(), .{
        .foreground = depth.rgbFrom24(0x0000ff),
    });
    try sink.PolyRectangle(
        ids.window().drawable(),
        ids.fg_gc(),
        .initComptime(&[_]x11.Rectangle{
            .{ .x = 60, .y = 20, .width = 15, .height = 15 },
            .{ .x = 80, .y = 20, .width = 15, .height = 15 },
        }),
    );
    try sink.writer.flush();

    const test_image_scanline: u18 = x11.calcScanline(
        image_format.scanline_pad,
        image_format.depth.byte(),
        test_image.width,
        .z_pixmap,
    );
    // our test image is small enough that this should always be true
    std.debug.assert(test_image.height <= x11.put_image.calcMaxHeight(test_image_scanline));
    const test_image_size: u18 = test_image.height * test_image_scanline;

    {
        const pad_len = try sink.PutImageStart(test_image_size, .{
            .format = .z_pixmap,
            .drawable = ids.window().drawable(),
            .gc_id = ids.fg_gc(),
            .width = test_image.width,
            .height = test_image.height,
            .x = 100,
            .y = 20,
            .depth = image_format.depth,
        });
        try writeTestImage(
            image_format,
            test_image.width,
            test_image.height,
            sink.writer,
        );
        try sink.PutImageFinish(pad_len);
    }

    // test a pixmap
    try sink.CreatePixmap(ids.pixmap(), ids.window().drawable(), .{
        .depth = image_format.depth,
        .width = test_image.width,
        .height = test_image.height,
    });

    {
        const pad_len = try sink.PutImageStart(test_image_size, .{
            .format = .z_pixmap,
            .drawable = ids.window().drawable(),
            .gc_id = ids.fg_gc(),
            .width = test_image.width,
            .height = test_image.height,
            .x = 0,
            .y = 0,
            .depth = image_format.depth,
        });
        try writeTestImage(
            image_format,
            test_image.width,
            test_image.height,
            sink.writer,
        );
        try sink.PutImageFinish(pad_len);
    }

    try sink.CopyArea(.{
        .src_drawable = ids.pixmap().drawable(),
        .dst_drawable = ids.window().drawable(),
        .gc = ids.fg_gc(),
        .src_x = 0,
        .src_y = 0,
        .dst_x = 120,
        .dst_y = 20,
        .width = test_image.width,
        .height = test_image.height,
    });

    try sink.FreePixmap(ids.pixmap());

    if (opt_render_ext) |render_ext| {
        // Capture a small 100x100 screenshot of the top-left of the root window and
        // composite it onto our window.
        try x11.render.Composite(sink, render_ext.opcode_base, .{
            .picture_operation = .over,
            .src_picture = ids.picture_root(),
            .mask_picture = x11.render.Picture.none,
            .dst_picture = ids.picture_window(),
            .src_x = 0,
            .src_y = 0,
            .mask_x = 0,
            .mask_y = 0,
            .dst_x = 50,
            .dst_y = 50,
            .width = 100,
            .height = 100,
        });

        // Exercise FillRectangles: draw colored rectangles on the window
        try x11.render.FillRectangles(sink, render_ext.opcode_base, .{
            .picture_operation = .over,
            .dst_picture = ids.picture_window(),
            .color = x11.render.Color.fromRgb24(0xff0000),
            .rects = .initComptime(&.{
                .{ .x = 200, .y = 50, .width = 60, .height = 40 },
                .{ .x = 270, .y = 50, .width = 60, .height = 40 },
            }),
        });
        try x11.render.FillRectangles(sink, render_ext.opcode_base, .{
            .picture_operation = .over,
            .dst_picture = ids.picture_window(),
            .color = .{ .red = 0, .green = 0xcccc, .blue = 0, .alpha = 0x8000 },
            .rects = .initComptime(&.{
                .{ .x = 230, .y = 70, .width = 80, .height = 40 },
            }),
        });

        // Exercise CreateSolidFill: create a solid blue picture and composite it
        const solid_blue = ids.solid_blue();
        try x11.render.CreateSolidFill(sink, render_ext.opcode_base, solid_blue, x11.render.Color.fromRgb24(0x0000ff));
        try x11.render.Composite(sink, render_ext.opcode_base, .{
            .picture_operation = .over,
            .src_picture = solid_blue,
            .mask_picture = x11.render.Picture.none,
            .dst_picture = ids.picture_window(),
            .src_x = 0,
            .src_y = 0,
            .mask_x = 0,
            .mask_y = 0,
            .dst_x = 200,
            .dst_y = 120,
            .width = 130,
            .height = 30,
        });
        try x11.render.FreePicture(sink, render_ext.opcode_base, solid_blue);
    }

    if (opt_shm) |shm| {
        // The same test image, but the server reads it from the shared memory
        // segment we wrote it to in setupShm instead of from the socket.
        try x11.shm.request.PutImage(sink, shm.opcode, .{
            .drawable = ids.window().drawable(),
            .gc_id = ids.fg_gc(),
            .total_width = test_image.width,
            .total_height = test_image.height,
            .src_width = test_image.width,
            .src_height = test_image.height,
            .dst_x = shm_test_image_pos.x,
            .dst_y = shm_test_image_pos.y,
            .depth = image_format.depth,
            .format = .z_pixmap,
            .send_event = true,
            .seg = ids.shm_seg(),
            .offset = 0,
        });
    }
}

const shm_test_image_pos: struct { x: i16, y: i16 } = .{ .x = 140, .y = 20 };

const Shm = struct {
    opcode: u8,
    event_base: u8,
};

/// Attaches a memfd holding the test image as an MIT-SHM segment. Returns null if
/// MIT-SHM can't be used: not on Linux, a TCP connection or the server lacks it.
fn setupShm(
    sink: *x11.RequestSink,
    source: *x11.Source,
    socket: std.posix.fd_t,
    ids: Ids,
    image_format: ImageFormat,
) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!?Shm {
    if (builtin.os.tag != .linux) return null;
    const linux = std.os.linux;
    {
        var addr: linux.sockaddr = undefined;
        var len: linux.socklen_t = @sizeOf(linux.sockaddr);
        switch (linux.errno(linux.getsockname(socket, &addr, &len))) {
            .SUCCESS => {},
            else => |e| std.debug.panic("getsockname failed, errno={d}", .{@backingInt(e)}),
        }
        if (addr.family != linux.AF.UNIX) {
            std.log.info("MIT-SHM: skipped, not a unix socket", .{});
            return null;
        }
    }
    const ext = try x11.draft.synchronousQueryExtension(source, sink, x11.shm.name) orelse return null;
    try x11.shm.request.QueryVersion(sink, ext.opcode_base);
    try sink.writer.flush();
    const version, const shared_pixmaps = try source.readSynchronousReplyFull(sink.sequence, .shm_QueryVersion);
    std.log.info("MIT-SHM version {}.{} shared_pixmaps={} pixmap_format={}", .{
        version.major, version.minor, shared_pixmaps, version.pixmap_format,
    });
    const v: x11.shm.Version = .{ .major = version.major, .minor = version.minor };
    if (!v.atLeast(x11.shm.attach_fd_version)) {
        std.log.info("MIT-SHM: skipped, version has no AttachFd", .{});
        return null;
    }

    const scanline = x11.calcScanline(image_format.scanline_pad, image_format.depth.byte(), test_image.width, .z_pixmap);
    const size: usize = @as(usize, scanline) * test_image.height;
    const fd: std.posix.fd_t = blk: {
        const rc = linux.memfd_create("zigx-testexample", linux.MFD.CLOEXEC);
        switch (linux.errno(rc)) {
            .SUCCESS => {},
            else => |e| std.debug.panic("memfd_create failed, errno={d}", .{@backingInt(e)}),
        }
        break :blk @intCast(rc);
    };
    defer switch (linux.errno(linux.close(fd))) {
        .SUCCESS => {},
        else => |e| std.debug.panic("close memfd failed, errno={d}", .{@backingInt(e)}),
    };
    switch (linux.errno(linux.ftruncate(fd, @intCast(size)))) {
        .SUCCESS => {},
        else => |e| std.debug.panic("ftruncate failed, errno={d}", .{@backingInt(e)}),
    }
    // never unmapped, the server reads it every time we render
    const mem = std.posix.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0) catch |err|
        std.debug.panic("mmap failed with {t}", .{err});
    var writer: std.Io.Writer = .fixed(mem);
    writeTestImage(image_format, test_image.width, test_image.height, &writer) catch unreachable;
    std.debug.assert(writer.end == size);

    x11.shm.request.AttachFd(sink, socket, ext.opcode_base, ids.shm_seg(), fd, true) catch |err| switch (err) {
        error.WriteFailed => |e| return e,
        else => |e| std.debug.panic("MIT-SHM AttachFd failed with {t}", .{e}),
    };
    return .{ .opcode = ext.opcode_base, .event_base = ext.event_base };
}

fn getTestImagePixel(row: usize) u24 {
    if (row < 5) return 0xff0000;
    if (row < 10) return 0xff00;
    return 0xff;
}

fn writeTestImage(
    image_format: ImageFormat,
    width: u16,
    height: u16,
    writer: *std.Io.Writer,
) error{WriteFailed}!void {
    const pixel_size: x11.PixelSize = .fromDepth(image_format.depth);
    const pixel_padding_size = (pixel_size.bitCount(u8) - image_format.depth.byte()) / 8;
    const scanline = x11.calcScanline(
        image_format.scanline_pad,
        image_format.depth.byte(),
        width,
        .z_pixmap,
    );
    const row_padding = scanline - (pixel_size.byteCount(u18) * @as(u18, width));

    var row: usize = 0;
    while (row < height) : (row += 1) {
        const color: u24 = getTestImagePixel(row);
        var col: usize = 0;
        while (col < width) : (col += 1) {
            switch (image_format.depth) {
                // currently assumes bpp is 16
                .@"16" => try writer.writeInt(
                    u16,
                    x11.rgb16From24(color),
                    image_format.endian,
                ),
                // currently assumes bpp is 24
                .@"24" => try writer.writeInt(
                    u24,
                    color,
                    image_format.endian,
                ),
                // currently assumes bpp is 32
                .@"32" => try writer.writeInt(
                    u32,
                    x11.rgb32From24(color),
                    image_format.endian,
                ),
                else => std.debug.panic("TODO: implement image depth {}", .{image_format.depth}),
            }
            try writer.splatByteAll(0, pixel_padding_size);
        }
        try writer.splatByteAll(0, row_padding);
    }
}

/// Grab the pixels from the window after we've rendered to it using `get_image` and
/// check that the test image pattern was *actually* drawn to the window.
fn checkTestImageIsDrawnToWindow(
    source: *x11.Source,
    reply: x11.servermsg.Reply,
    image_format: ImageFormat,
) !void {
    std.debug.assert(reply.flexible == image_format.depth.byte());

    const image = try source.read3Header(.GetImage);
    _ = image;
    const image_size = source.replyRemainingSize();
    std.debug.assert(image_size % 3 == 0);

    const expected_image_size = test_image.width * test_image.height * 4;
    if (expected_image_size != image_size) std.debug.panic("expected image size {} but got {}", .{ expected_image_size, image_size });

    var width_index: u16 = 0;
    var height_index: u16 = 0;

    const log_image = false;

    for (0..image_size / 4) |_| {
        if (width_index >= test_image.width) {
            // For Debugging: Print a newline after each row
            if (log_image) std.debug.print("\n", .{});
            width_index = 0;
            height_index += 1;
        }

        //  The image data might have padding on the end so make sure to stop when we expect the image to end
        std.debug.assert(height_index < test_image.height);
        // if (height_index >= test_image.height) {
        //     break;
        // }
        const pixel_value_raw = try source.takeReplyInt(u32);
        const pixel_value = if (image_format.endian == x11.native_endian) pixel_value_raw else @byteSwap(pixel_value_raw);

        if (log_image) std.debug.print("pixel[{}][{}]=0x{x}\n", .{ height_index, width_index, pixel_value });

        const actual_pixel = 0xffffff & pixel_value;
        const expected_pixel = getTestImagePixel(height_index);
        if (actual_pixel != expected_pixel) std.debug.panic(
            "expected pixel at row {} to be 0x{x} but got 0x{x}",
            .{ height_index, expected_pixel, actual_pixel },
        );
        width_index += 1;
    }
    std.debug.assert(source.replyRemainingSize() == 0);
}
