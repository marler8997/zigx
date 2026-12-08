//! For tests of requests that pass fds over a unix socket.

const std = @import("std");

pub const SocketpairOptions = struct {
    nonblock: bool = false,
};

pub fn socketpair(options: SocketpairOptions) ![2]i32 {
    var sockets: [2]i32 = undefined;
    const nonblock: u32 = if (options.nonblock) std.os.linux.SOCK.NONBLOCK else 0;
    try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.socketpair(
        std.os.linux.AF.UNIX,
        std.os.linux.SOCK.STREAM | nonblock,
        0,
        &sockets,
    )));
    return sockets;
}

/// The kernel doubles size, and raises it to its minimum.
pub fn setSendBufferSize(socket: i32, size: i32) !void {
    try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.setsockopt(
        socket,
        std.os.linux.SOL.SOCKET,
        std.os.linux.SO.SNDBUF,
        std.mem.asBytes(&size),
        @sizeOf(i32),
    )));
}

/// Reads what the socket has without waiting, which must fit in buffer, and
/// returns its size. Fds that come with it are closed.
pub fn readAvailable(socket: i32, buffer: []u8) !usize {
    var size: usize = 0;
    while (true) {
        try std.testing.expect(size < buffer.len);
        const rc = std.os.linux.recvfrom(
            socket,
            buffer[size..].ptr,
            buffer.len - size,
            std.os.linux.MSG.DONTWAIT,
            null,
            null,
        );
        switch (std.os.linux.errno(rc)) {
            .SUCCESS => size += rc,
            .AGAIN => return size,
            else => |e| {
                try std.testing.expectEqual(.SUCCESS, e);
                unreachable;
            },
        }
    }
}

pub fn memfd() !i32 {
    const rc = std.os.linux.memfd_create("test", 0);
    try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(rc));
    return @intCast(rc);
}

/// How many bytes one recvmsg read, and the fds that came with them, which
/// close closes.
pub const Received = struct {
    size: usize = 0,
    fds: [4]i32 = undefined,
    fd_count: usize = 0,

    pub fn recv(received: *Received, socket: i32, msg: []u8) !void {
        const Cmsg = extern struct { header: std.os.linux.cmsghdr, fds: [4]i32 };
        var cmsg: Cmsg = undefined;
        var iov = [_]std.posix.iovec{.{ .base = msg.ptr, .len = msg.len }};
        var msghdr: std.os.linux.msghdr = .{
            .name = null,
            .namelen = 0,
            .iov = &iov,
            .iovlen = iov.len,
            .control = &cmsg,
            .controllen = @sizeOf(Cmsg),
            .flags = 0,
        };
        // the sender already queued what it sent, so waiting would only turn
        // a failure into a hang
        const rc = std.os.linux.recvmsg(socket, &msghdr, std.os.linux.MSG.DONTWAIT);
        try std.testing.expectEqual(.SUCCESS, std.os.linux.errno(rc));
        received.size = rc;
        if (msghdr.controllen != 0) {
            received.fd_count = (cmsg.header.len - @offsetOf(Cmsg, "fds")) / @sizeOf(i32);
            received.fds = cmsg.fds;
        }
        try std.testing.expectEqual(0, msghdr.flags & std.os.linux.MSG.CTRUNC);
        if (msghdr.controllen == 0) return;
        try std.testing.expectEqual(std.os.linux.SOL.SOCKET, cmsg.header.level);
        try std.testing.expectEqual(std.os.linux.SCM.RIGHTS, cmsg.header.type);
    }

    pub fn close(received: *const Received) void {
        for (received.fds[0..received.fd_count]) |fd| closeFd(fd);
    }
};

/// Writes what it buffers to a socket, so a test sees what a flush sent.
pub const SocketWriter = struct {
    socket: i32,
    interface: std.Io.Writer,

    pub fn drain(
        w: *std.Io.Writer,
        data: []const []const u8,
        splat: usize,
    ) error{WriteFailed}!usize {
        _ = data;
        _ = splat;
        if (w.end == 0) @panic("SocketWriter only drains its buffer");
        const writer: *SocketWriter = @fieldParentPtr("interface", w);
        const rc = std.os.linux.write(writer.socket, w.buffer.ptr, w.end);
        std.testing.expectEqual(.SUCCESS, std.os.linux.errno(rc)) catch return error.WriteFailed;
        return w.consume(rc);
    }
};

pub fn closeFd(fd: i32) void {
    std.testing.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.close(fd))) catch
        @panic("close failed");
}

pub fn inode(fd: i32) !u64 {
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
