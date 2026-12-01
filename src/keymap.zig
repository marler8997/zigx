const std = @import("std");
const x11 = @import("x.zig");
const Combined = x11.charset.Combined;

pub const Case = @import("keysymcase.zig").Case;
pub const convertCase = @import("keysymcase.zig").convertCase;

const iso_lock: Combined = @fromBackingInt(0xfe01);
const void_symbol: Combined = @fromBackingInt(0xffffff);

/// The keysyms of keycodes 8 to 255, from GetKeyboardMapping.
pub const Full = struct {
    /// Groups 1 and 2 of each keycode, with lists shorter than 4 and groups
    /// with a NoSymbol second keysym filled in the way the core protocol says.
    array: [248][4]Combined,
    /// the keysyms anywhere in each keycode's list that give a modifier its meaning
    roles: [248]Roles,

    pub const Roles = packed struct(u8) {
        mode_switch: bool = false,
        num_lock: bool = false,
        caps_lock: bool = false,
        shift_lock: bool = false,
        _: u4 = 0,
    };

    pub fn initSynchronous(
        sink: *x11.RequestSink,
        source: *x11.Source,
        keycode_range: x11.KeycodeRange,
    ) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!Full {
        try sink.GetKeyboardMapping(keycode_range.min, keycode_range.count());
        try sink.writer.flush();
        const reply = try source.readSynchronousReply1(sink.sequence);
        return readReply(source, reply, keycode_range);
    }

    /// Reads the rest of a GetKeyboardMapping reply for keycode_range.
    pub fn readReply(
        source: *x11.Source,
        reply: x11.servermsg.Reply,
        keycode_range: x11.KeycodeRange,
    ) error{ ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!Full {
        const keysyms_per_keycode = reply.flexible;
        try source.replyDiscard(24);
        const expected_size = @as(u35, keycode_range.count()) * @as(u35, keysyms_per_keycode) * 4;
        const remaining_size = source.replyRemainingSize();
        if (remaining_size != expected_size) {
            x11.log.err("expected GetKeyboardMapping reply to be {} bytes but got {}", .{ expected_size, remaining_size });
            try source.discardRemaining();
            return error.UnexpectedMessage;
        }
        var keymap: Full = .{ .array = @splat(@splat(.void)), .roles = @splat(.{}) };
        for (keycode_range.min..@as(usize, keycode_range.max) + 1) |keycode| {
            var list: [4]Combined = @splat(.void);
            // ignoring trailing NoSymbol entries
            var len: usize = 0;
            var roles: Roles = .{};
            for (0..keysyms_per_keycode) |index| {
                const keysym: Combined = @fromBackingInt(try source.takeReplyInt(u32));
                if (index < list.len) list[index] = keysym;
                if (keysym != .void) len = index + 1;
                switch (keysym) {
                    .kbd_mode_switch_script_switch_character_set_switch => roles.mode_switch = true,
                    .kbd_num_lock => roles.num_lock = true,
                    // Xlib also treats ISO_Lock as CapsLock
                    .kbd_caps_lock, iso_lock => roles.caps_lock = true,
                    .kbd_shift_lock => roles.shift_lock = true,
                    else => {},
                }
            }
            // a list of 3 is already K1 K2 K3 NoSymbol
            const filled: [4]Combined = switch (len) {
                0, 1 => .{ list[0], .void, list[0], .void },
                2 => .{ list[0], list[1], list[0], list[1] },
                else => list,
            };
            keymap.array[keycode - 8] = fillGroup(filled[0], filled[1]) ++ fillGroup(filled[2], filled[3]);
            keymap.roles[keycode - 8] = roles;
        }
        std.debug.assert(source.replyRemainingSize() == 0);
        return keymap;
    }

    /// The keysym for a key event's keycode and state.
    pub fn getKeysym(
        keymap: *const Full,
        keycode: u8,
        state: x11.KeyButtonMask,
        modifiers: Modifiers,
    ) error{KeycodeTooSmall}!Combined {
        if (keycode < 8) return error.KeycodeTooSmall;
        const list = &keymap.array[keycode - 8];
        const mods = modifierBits(state);
        const group = if (mods & modifiers.group != 0) list[2..4] else list[0..2];
        const lock: Modifiers.Lock = if (state.lock) modifiers.lock else .none;
        const keysym = blk: {
            if (mods & modifiers.num_lock != 0 and isKeypad(group[1])) {
                break :blk if (state.shift or lock == .shift_lock) group[0] else group[1];
            }
            break :blk switch (lock) {
                .none => if (state.shift) group[1] else group[0],
                .caps_lock => caps: {
                    const second = convertCase(group[1]);
                    if (state.shift) break :caps second.upper;
                    // As Xlib does, an uppercase second keysym wins over
                    // uppercasing the first, which can have no case pair
                    // (Turkish's idotless I).
                    if (second.upper == group[1] and second.lower != second.upper) break :caps group[1];
                    break :caps convertCase(group[0]).upper;
                },
                .shift_lock => group[1],
            };
        };
        return if (keysym == void_symbol) .void else keysym;
    }
};

/// A group whose second keysym is NoSymbol is the first keysym twice, or its
/// lowercase and uppercase forms if it has both.
fn fillGroup(first: Combined, second: Combined) [2]Combined {
    if (second != .void) return .{ first, second };
    const case = convertCase(first);
    if (case.lower != case.upper) return .{ case.lower, case.upper };
    return .{ first, first };
}

fn isKeypad(keysym: Combined) bool {
    return switch (@backingInt(keysym)) {
        0xff80...0xffbd, 0x11000000...0x1100ffff => true,
        else => false,
    };
}

/// Shift, Lock, Control and Mod1 to Mod5, bit i is modifier i.
fn modifierBits(state: x11.KeyButtonMask) u8 {
    return @truncate(@as(u16, @bitCast(state)));
}
const mod1_to_mod5: u8 = 0xf8;
const lock_bit: u8 = 0x02;

/// The modifiers each of keycodes 8 to 255 is attached to, from GetModifierMapping.
pub const ModifierMap = struct {
    /// Shift, Lock, Control and Mod1 to Mod5, bit i is modifier i
    keycode_modifiers: [248]u8,

    pub fn initSynchronous(
        sink: *x11.RequestSink,
        source: *x11.Source,
    ) error{ WriteFailed, ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!ModifierMap {
        try sink.GetModifierMapping();
        try sink.writer.flush();
        const reply = try source.readSynchronousReply1(sink.sequence);
        return readReply(source, reply);
    }

    /// Reads the rest of a GetModifierMapping reply.
    pub fn readReply(
        source: *x11.Source,
        reply: x11.servermsg.Reply,
    ) error{ ReadFailed, EndOfStream, Protocol, UnexpectedMessage }!ModifierMap {
        const keycodes_per_modifier = reply.flexible;
        try source.replyDiscard(24);
        const expected_size = @as(u35, keycodes_per_modifier) * 8;
        const remaining_size = source.replyRemainingSize();
        if (remaining_size != expected_size) {
            x11.log.err("expected GetModifierMapping reply to be {} bytes but got {}", .{ expected_size, remaining_size });
            try source.discardRemaining();
            return error.UnexpectedMessage;
        }
        var map: ModifierMap = .{ .keycode_modifiers = @splat(0) };
        for (0..8) |modifier| {
            for (0..keycodes_per_modifier) |_| {
                const keycode = try source.takeReplyInt(u8);
                // 0 is an unused entry
                if (keycode == 0) continue;
                if (keycode < 8) {
                    x11.log.err("GetModifierMapping reply has keycode {}, the minimum is 8", .{keycode});
                    try source.discardRemaining();
                    return error.UnexpectedMessage;
                }
                map.keycode_modifiers[keycode - 8] |= @as(u8, 1) << @intCast(modifier);
            }
        }
        std.debug.assert(source.replyRemainingSize() == 0);
        return map;
    }
};

/// What the modifiers mean, from the keysyms of the keycodes attached to them.
pub const Modifiers = struct {
    /// the Mod1 to Mod5 bits that select group 2 (have Mode_switch)
    group: u8,
    /// the Mod1 to Mod5 bits that are NumLock
    num_lock: u8,
    lock: Lock,

    pub const Lock = enum { none, caps_lock, shift_lock };

    pub fn init(keymap: *const Full, modifier_map: *const ModifierMap) Modifiers {
        var result: Modifiers = .{ .group = 0, .num_lock = 0, .lock = .none };
        for (keymap.roles, modifier_map.keycode_modifiers) |roles, modifiers| {
            if (roles.mode_switch) result.group |= modifiers & mod1_to_mod5;
            if (roles.num_lock) result.num_lock |= modifiers & mod1_to_mod5;
            if (modifiers & lock_bit != 0) {
                // CapsLock wins when Lock could be either
                if (roles.caps_lock) {
                    result.lock = .caps_lock;
                } else if (roles.shift_lock and result.lock == .none) {
                    result.lock = .shift_lock;
                }
            }
        }
        return result;
    }
};
