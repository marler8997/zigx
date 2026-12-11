//! Presents two pixmaps with explicit sync, each with its own DRM timeline
//! syncobj, then waits for the server to signal the first one's release
//! point, which it does once the second replaces it. Needs DRI3 1.4,
//! Present 1.4, and a window whose Present capabilities have syncobj, such
//! as on Xwayland 24.1 under a compositor with linux-drm-syncobj-v1. On
//! other servers it logs what's missing and exits successfully.
const std = @import("std");
const x11 = @import("x11");

pub const std_options: std.Options = .{ .io_vtable = .threaded };

pub const log_level = std.log.Level.info;

const window_size = 200;
const colors = [2]u32{ 0x3366cc, 0xcc6633 };

const Ids = struct {
    range: x11.IdRange,
    fn window(ids: Ids) x11.Window {
        return ids.range.addAssumeCapacity(0).window();
    }
    fn gc(ids: Ids) x11.GraphicsContext {
        return ids.range.addAssumeCapacity(1).graphicsContext();
    }
    fn pixmap(ids: Ids, index: usize) x11.Pixmap {
        return ids.range.addAssumeCapacity(@intCast(2 + index)).pixmap();
    }
    fn syncobj(ids: Ids, index: usize) x11.dri3.Syncobj {
        return @fromBackingInt(@backingInt(ids.range.addAssumeCapacity(@intCast(4 + index))));
    }
    fn presentEvent(ids: Ids) u32 {
        return @backingInt(ids.range.addAssumeCapacity(6));
    }
    const needed_capacity = 7;
};

const Screen = struct {
    root: x11.Window,
    visual: x11.Visual,
    depth: x11.Depth,
};

pub fn main(init: std.process.Init.Minimal) !void {
    var threaded: std.Io.Threaded = .init(.failing, .{ .environ = init.environ });
    defer threaded.deinit();
    const io = threaded.io();
    const stream: std.Io.net.Stream, const ids: Ids, const screen: Screen = blk: {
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
        const id_range = try x11.IdRange.init(setup.resource_id_base, setup.resource_id_mask);
        if (id_range.capacity() < Ids.needed_capacity) {
            std.log.err(
                "X server id range capacity {} is less than needed {}",
                .{ id_range.capacity(), Ids.needed_capacity },
            );
            std.process.exit(0xff);
        }
        break :blk .{ socket_reader.stream, .{ .range = id_range }, .{
            .root = screen.root,
            .visual = screen.root_visual,
            .depth = x11.Depth.init(screen.root_depth) orelse std.debug.panic(
                "unsupported depth {}",
                .{screen.root_depth},
            ),
        } };
    };
    defer x11.disconnect(io, stream);

    var write_buffer: [1000]u8 = undefined;
    var read_buffer: [1000]u8 = undefined;
    var socket_writer = stream.writer(io, &write_buffer);
    var socket_reader = stream.reader(io, &read_buffer);
    var sink: x11.RequestSink = .{ .writer = &socket_writer.interface };
    var source: x11.Source = .initAfterSetup(&socket_reader.interface);
    run(&sink, &source, stream.socket.handle, ids, &screen) catch |err| switch (err) {
        error.WriteFailed => |e| return x11.onWriteError(e, socket_writer.err.?),
        error.ReadFailed, error.EndOfStream, error.Protocol => |e| return source.onReadError(
            e,
            socket_reader.err,
        ),
        error.UnexpectedMessage => |e| return e,
    };
}

fn run(
    sink: *x11.RequestSink,
    source: *x11.Source,
    socket: std.posix.fd_t,
    ids: Ids,
    screen: *const Screen,
) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!void {
    const dri3 = try x11.draft.synchronousQueryExtension(source, sink, x11.dri3.name) orelse {
        std.log.info("the server has no DRI3", .{});
        return;
    };
    {
        try x11.dri3.queryVersion(sink, dri3.opcode_base, 1, 4);
        try sink.writer.flush();
        const reply, _ = try source.readSynchronousReplyFull(sink.sequence, .dri3_QueryVersion);
        std.log.info("DRI3 {d}.{d}", .{ reply.major, reply.minor });
        const version: x11.dri3.Version = .{ .major = reply.major, .minor = reply.minor };
        if (!version.atLeast(.{ .major = 1, .minor = 4 })) {
            std.log.info("syncobjs need DRI3 1.4", .{});
            return;
        }
    }
    const present = try x11.draft.synchronousQueryExtension(source, sink, x11.present.name) orelse {
        std.log.info("the server has no Present", .{});
        return;
    };
    {
        try x11.present.queryVersion(sink, present.opcode_base, 1, 4);
        try sink.writer.flush();
        const reply, _ = try source.readSynchronousReplyFull(
            sink.sequence,
            .present_QueryVersion,
        );
        std.log.info("Present {d}.{d}", .{ reply.major, reply.minor });
        if (reply.major == 1 and reply.minor < 4) {
            std.log.info("PresentPixmapSynced needs Present 1.4", .{});
            return;
        }
    }

    try sink.CreateWindow(.{
        .window_id = ids.window(),
        .parent_window_id = screen.root,
        .depth = 0,
        .x = 0,
        .y = 0,
        .width = window_size,
        .height = window_size,
        .border_width = 0,
        .class = .input_output,
        .visual_id = screen.visual,
    }, .{
        .event_mask = .{ .Exposure = 1 },
    });
    {
        try x11.present.queryCapabilities(sink, present.opcode_base, @backingInt(ids.window()));
        try sink.writer.flush();
        const reply, _ = try source.readSynchronousReplyFull(
            sink.sequence,
            .present_QueryCapabilities,
        );
        std.log.info("Present capabilities {}", .{reply.capabilities});
        if (!reply.capabilities.syncobj) {
            std.log.info("the window's Present capabilities have no syncobj", .{});
            return;
        }
    }

    const drm = try openDri3(sink, source, socket, dri3.opcode_base, screen.root);
    defer closeFd(drm);
    var cap: extern struct { capability: u64, value: u64 } = .{
        .capability = drm_cap_syncobj_timeline,
        .value = 0,
    };
    drmIoctl(drm, 0x0c, @TypeOf(cap), &cap, "DRM_IOCTL_GET_CAP");
    if (cap.value == 0) std.debug.panic(
        "the server has syncobj capabilities, but its DRM device has no timelines",
        .{},
    );

    var handles: [2]u32 = undefined;
    for (&handles, 0..) |*handle, index| {
        var create: extern struct { handle: u32, flags: u32 } = .{ .handle = 0, .flags = 0 };
        drmIoctl(drm, 0xbf, @TypeOf(create), &create, "DRM_IOCTL_SYNCOBJ_CREATE");
        handle.* = create.handle;
        var export_args: extern struct {
            handle: u32,
            flags: u32,
            fd: i32,
            pad: u32,
            point: u64,
        } = .{ .handle = create.handle, .flags = 0, .fd = -1, .pad = 0, .point = 0 };
        drmIoctl(drm, 0xc1, @TypeOf(export_args), &export_args, "DRM_IOCTL_SYNCOBJ_HANDLE_TO_FD");
        defer closeFd(export_args.fd);
        x11.dri3.importSyncobj(
            sink,
            socket,
            dri3.opcode_base,
            ids.syncobj(index),
            ids.window().drawable(),
            export_args.fd,
        ) catch |e| switch (e) {
            error.WriteFailed => |w| return w,
            else => std.debug.panic("DRI3 ImportSyncobj failed: {t}", .{e}),
        };
    }

    try sink.CreateGc(ids.gc(), ids.window().drawable(), .{});
    for (colors, 0..) |color, index| {
        try sink.CreatePixmap(ids.pixmap(index), ids.window().drawable(), .{
            .depth = screen.depth,
            .width = window_size,
            .height = window_size,
        });
        try sink.ChangeGc(ids.gc(), .{ .foreground = color });
        try sink.PolyFillRectangle(ids.pixmap(index).drawable(), ids.gc(), .initAssume(&.{.{
            .x = 0,
            .y = 0,
            .width = window_size,
            .height = window_size,
        }}));
    }
    try x11.present.selectInput(
        sink,
        present.opcode_base,
        ids.presentEvent(),
        ids.window(),
        .{ .complete_notify = true },
    );
    try sink.MapWindow(ids.window());
    try sink.writer.flush();
    while (true) switch (try source.readKind()) {
        .Expose => {
            _ = try source.read2(.Expose);
            break;
        },
        .MappingNotify => try source.discardRemaining(),
        else => std.debug.panic("unexpected message {f}", .{source.readFmtDropError()}),
    };

    // signaled after the request, so the server has to wait on it
    const acquire_point: u64 = 1;
    const release_point: u64 = 2;
    for (handles, 0..) |handle, index| {
        try x11.present.presentPixmapSynced(sink, present.opcode_base, .{
            .window = ids.window(),
            .pixmap = ids.pixmap(index),
            .serial = @intCast(index),
            .acquire_syncobj = ids.syncobj(index),
            .release_syncobj = ids.syncobj(index),
            .acquire_point = acquire_point,
            .release_point = release_point,
            .options = .{},
            .target_msc = 0,
            .divisor = 0,
            .remainder = 0,
        });
        try sink.writer.flush();
        var signal = timelineArray(&handle, &acquire_point);
        drmIoctl(drm, 0xcd, TimelineArray, &signal, "DRM_IOCTL_SYNCOBJ_TIMELINE_SIGNAL");
    }

    var completed: usize = 0;
    while (completed < handles.len) switch (try source.readKind()) {
        .GenericEvent => {
            const event = try source.read2(.GenericEvent);
            if (!event.isPresentCompleteNotify(present.opcode_base)) {
                std.debug.panic("unexpected {}", .{event});
            }
            const complete = try source.read3Full(.present_CompleteNotify);
            if (complete.serial != completed) std.debug.panic(
                "CompleteNotify for serial {d}, expected {d}",
                .{ complete.serial, completed },
            );
            std.log.info("presented pixmap {d}", .{complete.serial});
            completed += 1;
        },
        .Expose, .MappingNotify => try source.discardRemaining(),
        else => std.debug.panic("unexpected message {f}", .{source.readFmtDropError()}),
    };

    var wait: extern struct {
        handles: u64,
        points: u64,
        timeout_nsec: i64,
        count_handles: u32,
        flags: u32,
        first_signaled: u32,
        pad: u32,
        deadline_nsec: u64,
    } = .{
        .handles = @intFromPtr(&handles[0]),
        .points = @intFromPtr(&release_point),
        .timeout_nsec = std.math.maxInt(i64),
        .count_handles = 1,
        // the server may not have attached a fence to the point yet
        .flags = drm_syncobj_wait_flags_wait_for_submit,
        .first_signaled = 0,
        .pad = 0,
        .deadline_nsec = 0,
    };
    drmIoctl(drm, 0xca, @TypeOf(wait), &wait, "DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT");
    std.log.info("the server released pixmap 0", .{});

    for (0..handles.len) |index| {
        try x11.dri3.freeSyncobj(sink, dri3.opcode_base, ids.syncobj(index));
        try sink.FreePixmap(ids.pixmap(index));
    }
    try sink.writer.flush();
}

/// DRI3 Open's reply comes with the fd, which a read would drop, so this
/// reads the reply with recvmsg, with nothing else buffered before it.
fn openDri3(
    sink: *x11.RequestSink,
    source: *x11.Source,
    socket: std.posix.fd_t,
    opcode: u8,
    root: x11.Window,
) error{WriteFailed}!std.posix.fd_t {
    if (source.reader.bufferedLen() != 0) std.debug.panic(
        "{d} bytes buffered before DRI3 Open's reply",
        .{source.reader.bufferedLen()},
    );
    try x11.dri3.open(sink, opcode, root.drawable(), 0);
    try sink.writer.flush();

    var reply: [32]u8 = undefined;
    const Cmsg = extern struct { header: std.os.linux.cmsghdr, fd: i32 };
    var cmsg: Cmsg = undefined;
    var iov = [_]std.posix.iovec{.{ .base = &reply, .len = reply.len }};
    var msghdr: std.os.linux.msghdr = .{
        .name = null,
        .namelen = 0,
        .iov = &iov,
        .iovlen = iov.len,
        .control = &cmsg,
        .controllen = @sizeOf(Cmsg),
        .flags = 0,
    };
    const rc = while (true) {
        const rc = std.os.linux.recvmsg(socket, &msghdr, std.os.linux.MSG.CMSG_CLOEXEC);
        switch (std.os.linux.errno(rc)) {
            .SUCCESS => break rc,
            .INTR => {},
            else => |e| std.debug.panic("recvmsg failed, errno {d}", .{@backingInt(e)}),
        }
    };
    if (rc != reply.len) std.debug.panic("DRI3 Open's reply is {d} bytes", .{rc});
    if (reply[0] != 1) std.debug.panic("DRI3 Open failed: {any}", .{reply});
    if (reply[1] != 1) std.debug.panic("DRI3 Open's reply has {d} fds", .{reply[1]});
    const sequence = std.mem.readInt(u16, reply[2..4], x11.native_endian);
    if (sequence != sink.sequence) std.debug.panic(
        "DRI3 Open's reply has sequence {d}, expected {d}",
        .{ sequence, sink.sequence },
    );
    if (msghdr.flags & std.os.linux.MSG.CTRUNC != 0 or msghdr.controllen == 0 or
        cmsg.header.level != std.os.linux.SOL.SOCKET or
        cmsg.header.type != std.os.linux.SCM.RIGHTS)
    {
        std.debug.panic("DRI3 Open's reply came without its fd", .{});
    }
    return cmsg.fd;
}

const drm_cap_syncobj_timeline = 0x14;
const drm_syncobj_wait_flags_wait_for_submit = 1 << 1;

const TimelineArray = extern struct {
    handles: u64,
    points: u64,
    count_handles: u32,
    flags: u32,
};

fn timelineArray(handle: *const u32, point: *const u64) TimelineArray {
    return .{
        .handles = @intFromPtr(handle),
        .points = @intFromPtr(point),
        .count_handles = 1,
        .flags = 0,
    };
}

fn drmIoctl(
    fd: std.posix.fd_t,
    comptime nr: u8,
    comptime T: type,
    arg: *T,
    name: []const u8,
) void {
    const request = std.os.linux.IOCTL.IOWR('d', nr, T);
    while (true) switch (std.os.linux.errno(std.os.linux.ioctl(fd, request, @intFromPtr(arg)))) {
        .SUCCESS => return,
        .INTR => {},
        else => |e| std.debug.panic("{s} failed, errno {d}", .{ name, @backingInt(e) }),
    };
}

fn closeFd(fd: std.posix.fd_t) void {
    switch (std.os.linux.errno(std.os.linux.close(fd))) {
        .SUCCESS => {},
        else => |e| std.debug.panic("close failed, errno {d}", .{@backingInt(e)}),
    }
}
