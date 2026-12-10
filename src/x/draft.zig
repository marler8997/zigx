//! This file contains apis that I'm unsure whether to include as they are.
pub const ConnectError = error{
    BadDisplay,

    // Errors resulting from connect
    SystemResources,
    AccessDenied,
    PermissionDenied,
    FileNotFound,
    ProcessFdQuotaExceeded,
    SystemFdQuotaExceeded,
    ConnectionRefused,
    UnknownHostName,
    Canceled,
    Unexpected,

    // Error from authenticate error
    AuthRejected,
};
pub fn connect(
    io: std.Io,
    display_env: x11.DisplayEnv,
    auth_env: x11.AuthEnv,
    read_buffer: []u8,
) ConnectError!x11.Authenticator.Success {
    var display_buf: [if (builtin.os.tag == .windows) x11.max_display_len else 0]u8 = undefined;
    const display = x11.getDisplay(display_env, &display_buf) catch |e| return switch (e) {
        error.DisplayTooLong => error.BadDisplay,
    };
    x11.log.info("DISPLAY {f}", .{display});
    const parsed_display = x11.parseDisplay(display) catch |err| {
        x11.log.err("invalid DISPLAY {f}: {s}", .{ display, @errorName(err) });
        return error.BadDisplay;
    };
    const host = x11.getHost(display, &parsed_display) catch |err| switch (err) {
        error.X11BadDisplay => {
            x11.log.err("DISPLAY {f} is not a valid host", .{display});
            return error.BadDisplay;
        },
    };
    const address, const initial_stream = x11.connect(io, &host) catch |err| return switch (err) {
        error.SystemResources,
        error.AccessDenied,
        error.Unexpected,
        error.PermissionDenied,
        error.FileNotFound,
        error.ProcessFdQuotaExceeded,
        error.SystemFdQuotaExceeded,
        error.ConnectionRefused,
        error.UnknownHostName,
        error.Canceled,
        => |e| {
            x11.log.err("connect to {f} failed with {s}", .{ host, @errorName(err) });
            return e;
        },
    };
    // no defer cleanup, we're immediately passing ownership of stream to authenticate
    x11.log.info("connected to {f}", .{address});
    return x11.draft.authenticate(
        io,
        auth_env,
        display,
        &parsed_display,
        &host,
        &address,
        initial_stream,
        read_buffer,
        .{},
    );
}

/// Takes ownership of `initial_stream`.
pub fn authenticate(
    io: std.Io,
    auth_env: x11.AuthEnv,
    display: x11.Display,
    parsed_display: *const x11.ParsedDisplay,
    host: *const x11.Host,
    address: *const x11.Address,
    initial_stream: std.Io.net.Stream,
    stream_read_buffer: []u8,
    opt: struct {
        order: x11.Authenticator.Order = .auth_first,
    },
) error{AuthRejected}!x11.Authenticator.Success {
    var filename_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var authenticator: x11.Authenticator = .{
        .io = io,
        .auth_env = auth_env,
        .display = display,
        .parsed_display = parsed_display,
        .host = host,
        .address = address,
        .stream = initial_stream,
        .stream_read_buffer = stream_read_buffer,
        .filename_buffer = &filename_buffer,
        .order = opt.order,
    };
    defer authenticator.deinit();
    while (true) switch (authenticator.next()) {
        .reply => |reply| switch (reply) {
            .success => |success| return success,
            .failed => |f| x11.log.err(
                "server (version {}.{}) reported failure '{s}'",
                .{ f.version_major, f.version_minor, f.reason() },
            ),
        },
        .done => |done| {
            switch (done.reason) {
                .reconnect_error => |err| {
                    x11.log.err(
                        "reconnect (to try a new auth) failed with {s} ({} attempts, {} auth entries skipped)",
                        .{ @errorName(err), done.attempt_count, done.skip_count },
                    );
                },
                .no_more_auth => {
                    x11.log.err(
                        "failed to connect ({} attempts, {} auth entries skipped)",
                        .{ done.attempt_count, done.skip_count },
                    );
                },
            }
            return error.AuthRejected;
        },
        .get_auth_filename_error => |err| {
            x11.log.err("get auth filename ({s}) failed with {s}", .{ auth_env.context(), @errorName(err) });
        },
        .open_auth_file_error => |e| {
            // it's important to not log errors if it's not an error as logging an error causes zig tests to fail.
            // This treats a missing auth file as an info log (not an error log) if no XAUTHORITY was set.
            const kind: enum { info, err } = switch (e.err) {
                error.FileNotFound => if (builtin.os.tag != .windows and auth_env.data == .HOME) .info else .err,
                else => .err,
            };
            switch (kind) {
                inline else => |ct| @field(x11.log, @tagName(ct))(
                    "open auth file '{s}' ({s}) failed with {s}",
                    .{ e.filename, auth_env.context(), @errorName(e.err) },
                ),
            }
        },
        .auth_file_opened => |f| {
            x11.log.info("opened auth file '{s}' ({s})", .{ f.filename, auth_env.context() });
        },
        .io_error => |e| switch (e) {
            .write_error => |err| {
                x11.log.err("write to server failed with {s}", .{@errorName(err)});
            },
            .read_error => |err| {
                x11.log.err("read from server failed with {s}", .{@errorName(err)});
            },
            .protocol => {
                x11.log.err("server sent unexpected data", .{});
            },
        },
    };
}

/// Sends and receives QueryExtension synchronously when no events are expected, see
/// Source.readSynchronousReply1.
pub fn synchronousQueryExtension(
    source: *x11.Source,
    sink: *x11.RequestSink,
    name: x11.Slice(u16, [*]const u8),
) !?x11.Extension {
    try sink.QueryExtension(name);
    try sink.writer.flush();
    const extension, _ = try source.readSynchronousReplyFull(sink.sequence, .QueryExtension);
    const result: ?x11.Extension = try .init(extension);
    std.log.info("extension '{s}': {?}", .{ name.nativeSlice(), result });
    return result;
}

const builtin = @import("builtin");
const std = @import("std");
const x11 = @import("../x.zig");
