fn setupReply(
    // the serialized reply starting at the list of formats
    comptime serialized: []const u8,
    comptime named_ct: struct {
        vendor: []const u8,
    },
    named: struct {
        root_screen_count: u8,
        format_count: u8,
    },
) [
    @sizeOf(x11.Setup) +
        named_ct.vendor.len +
        x11.pad4Len(@truncate(named_ct.vendor.len)) +
        serialized.len
]u8 {
    var result: [
        @sizeOf(x11.Setup) +
            named_ct.vendor.len +
            x11.pad4Len(@truncate(named_ct.vendor.len)) +
            serialized.len
    ]u8 = undefined;

    {
        const setup: x11.Setup = .{
            .status = .success,
            .unused1 = undefined,
            .version_major = 11,
            .version_minor = 0,
            .word_count = @divExact(result.len - 8, 4),
            .release_number = 12101008,
            .resource_id_base = @fromBackingInt(@intCast(396361728)),
            .resource_id_mask = @fromBackingInt(@intCast(0x1fffff)),
            .motion_buffer_size = 256,
            .vendor_len = @intCast(named_ct.vendor.len),
            .max_request_len = 0xffff,
            .root_screen_count = named.root_screen_count,
            .format_count = named.format_count,
            .image_byte_order = .lsb_first,
            .bitmap_format_bit_order = 0,
            .bitmap_format_scanline_unit = 32,
            .bitmap_format_scanline_pad = 32,
            .min_keycode = 8,
            .max_keycode = 255,
            .unused2 = undefined,
        };
        @memcpy(result[0..@sizeOf(x11.Setup)], std.mem.asBytes(&setup));
    }
    @memcpy(
        result[@sizeOf(x11.Setup)..][0..named_ct.vendor.len],
        named_ct.vendor,
    );
    @memcpy(
        result[@sizeOf(x11.Setup) +
            named_ct.vendor.len +
            x11.pad4Len(@truncate(named_ct.vendor.len)) ..],
        serialized,
    );
    return result;
}

// Pre-serialized setup reply data along with some of the expected
// data already deserialized.
pub const test_data = struct {
    pub const formats = [4]x11.Format{
        .{ .depth = 1, .bits_per_pixel = 1, .scanline_pad = 32, ._ = .{ 0, 0, 0, 0, 0 } },
        .{ .depth = 4, .bits_per_pixel = 8, .scanline_pad = 32, ._ = .{ 0, 0, 0, 0, 0 } },
        .{ .depth = 24, .bits_per_pixel = 32, .scanline_pad = 32, ._ = .{ 0, 0, 0, 0, 0 } },
        .{ .depth = 32, .bits_per_pixel = 32, .scanline_pad = 32, ._ = .{ 0, 0, 0, 0, 0 } },
    };
    pub const depths = [4]x11.ScreenDepth{
        .{ .depth = 1, .unused0 = 0, .visual_type_count = 3, .unused1 = 0 },
        .{ .depth = 4, .unused0 = 0, .visual_type_count = 3, .unused1 = 0 },
        .{ .depth = 24, .unused0 = 0, .visual_type_count = 3, .unused1 = 0 },
        .{ .depth = 32, .unused0 = 0, .visual_type_count = 3, .unused1 = 0 },
    };
    const serialized = [_]u8{
        0x01, 0x01, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x08, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x20, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0xb3, 0x07, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3f, 0x80, 0xfa, 0x00, 0x00, 0x0f, 0x70, 0x08, 0xf7, 0x03, 0x3b, 0x02, 0x01, 0x00, 0x01, 0x00, 0x21, 0x00, 0x00, 0x00, 0x01, 0x00, 0x18, 0x04, 0x01, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x21, 0x00, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x93, 0x06, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x9a, 0x07, 0x00, 0x00, 0x05, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x7c, 0x00, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x9b, 0x07, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xb1, 0x07, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xb4, 0x07, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3f, 0x80, 0xfa, 0x00, 0x80, 0x07, 0x38, 0x04, 0xf7, 0x03, 0x3b, 0x02, 0x01, 0x00, 0x01, 0x00, 0x21, 0x00, 0x00, 0x00, 0x01, 0x00, 0x18, 0x04, 0x01, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x21, 0x00, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x93, 0x06, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x9a, 0x07, 0x00, 0x00, 0x05, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x7c, 0x00, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x9b, 0x07, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xb1, 0x07, 0x00, 0x00, 0x04, 0x08, 0x00, 0x01, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    // verifies that the given visual at the given depth/index is what's in the serialized data
    fn expectVisual(screen_depth: x11.ScreenDepth, visual_index: usize, visual: x11.VisualType) !void {
        switch (screen_depth.depth) {
            1, 4 => {
                std.debug.assert(visual_index <= 4);
                try testing.expectEqual(x11.Visual.fromInt(0), visual.id);
                try testing.expectEqual(x11.NonExhaustive(x11.VisualType.Class).static_gray, visual.class);
                try testing.expectEqual(@as(u8, 0), visual.bits_per_rgb_value);
                try testing.expectEqual(@as(u16, 0), visual.colormap_entries);
                try testing.expectEqual(@as(u32, 0), visual.red_mask);
                try testing.expectEqual(@as(u32, 0), visual.green_mask);
                try testing.expectEqual(@as(u32, 0), visual.blue_mask);
                try testing.expectEqual(@as(u32, 0), visual.unused);
            },
            24 => switch (visual_index) {
                0 => {
                    try testing.expectEqual(x11.Visual.fromInt(33), visual.id);
                    try testing.expectEqual(x11.NonExhaustive(x11.VisualType.Class).true_color, visual.class);
                    try testing.expectEqual(@as(u8, 8), visual.bits_per_rgb_value);
                    try testing.expectEqual(@as(u16, 256), visual.colormap_entries);
                    try testing.expectEqual(@as(u32, 0xff0000), visual.red_mask);
                    try testing.expectEqual(@as(u32, 0x00ff00), visual.green_mask);
                    try testing.expectEqual(@as(u32, 0x0000ff), visual.blue_mask);
                    try testing.expectEqual(@as(u32, 0), visual.unused);
                },
                1 => {
                    try testing.expectEqual(x11.Visual.fromInt(1683), visual.id);
                },
                2 => {
                    try testing.expectEqual(x11.Visual.fromInt(1946), visual.id);
                    try testing.expectEqual(x11.NonExhaustive(x11.VisualType.Class).direct_color, visual.class);
                },
                else => unreachable,
            },
            32 => switch (visual_index) {
                0 => {
                    try testing.expectEqual(x11.Visual.fromInt(124), visual.id);
                    try testing.expectEqual(x11.NonExhaustive(x11.VisualType.Class).true_color, visual.class);
                    try testing.expectEqual(@as(u8, 8), visual.bits_per_rgb_value);
                    try testing.expectEqual(@as(u16, 256), visual.colormap_entries);
                    try testing.expectEqual(@as(u32, 0xff0000), visual.red_mask);
                    try testing.expectEqual(@as(u32, 0x00ff00), visual.green_mask);
                    try testing.expectEqual(@as(u32, 0x0000ff), visual.blue_mask);
                    try testing.expectEqual(@as(u32, 0), visual.unused);
                },
                1 => {
                    try testing.expectEqual(x11.Visual.fromInt(1947), visual.id);
                },
                2 => {
                    try testing.expectEqual(x11.Visual.fromInt(1969), visual.id);
                },
                else => unreachable,
            },
            else => unreachable,
        }
    }
};

fn testParseDisplay(
    string: []const u8,
    proto: ?x11.Protocol,
    host: []const u8,
    display_num: u16,
    screen: ?u32,
) !void {
    const display: x11.Display = .{ .string = string };
    const parsed = try x11.parseDisplay(display);
    try testing.expectEqual(proto, parsed.proto);
    try testing.expectEqualSlices(u8, host, display.host(&parsed));
    try testing.expectEqual(x11.DisplayNum.fromInt(display_num), parsed.display_num);
    try testing.expectEqual(screen, parsed.preferredScreen);
}

test "parseDisplay" {
    // no need to test the empty string case, it triggers an assert and a client passing
    // one is a bug that needs to be fixed
    try testing.expectError(error.HasMultipleProtocols, x11.parseDisplay(.init("tcp//")));
    try testing.expectError(error.NoDisplayNumber, x11.parseDisplay(.init("0")));
    try testing.expectError(error.NoDisplayNumber, x11.parseDisplay(.init("unix/")));
    try testing.expectError(error.NoDisplayNumber, x11.parseDisplay(.init("inet/1")));
    try testing.expectError(error.NoDisplayNumber, x11.parseDisplay(.init(":")));

    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":a")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":0a")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":0a.")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":0a.0")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":1x")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":1x11.")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":1x11.10")));
    try testing.expectError(error.BadDisplayNumber, x11.parseDisplay(.init(":70000")));

    try testing.expectError(error.BadScreenNumber, x11.parseDisplay(.init(":1.x")));
    try testing.expectError(error.BadScreenNumber, x11.parseDisplay(.init(":1.0x")));
    // TODO: should this be an error or no????
    //try testing.expectError(error.BadScreenNumber, x11.parseDisplay(.init(":1.")));

    try testParseDisplay("tcp/host:123.456", .tcp, "host", 123, 456);
    try testParseDisplay("host:123.456", null, "host", 123, 456);
    try testParseDisplay(":123.456", null, "", 123, 456);
    try testParseDisplay(":123", null, "", 123, null);
    try testParseDisplay("inet6/:43", .inet6, "", 43, null);
    try testParseDisplay("/", null, "/", 0, null);
    try testParseDisplay("/some/file/path/x0", null, "/some/file/path/x0", 0, null);

    if (builtin.os.tag == .windows) {
        try testParseDisplay("w32", .w32, "", 0, null);
    } else {
        try testing.expectError(error.NoDisplayNumber, x11.parseDisplay(.init("w32")));
    }
}

const zigx_vendor = "ZigxTest";

test "parse setup reply" {
    const buffer = setupReply(&test_data.serialized, .{
        .vendor = zigx_vendor,
    }, .{
        .root_screen_count = 2,
        .format_count = 4,
    });
    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    const setup = try x11.readSetupSuccess(&buffer_reader);
    var source: x11.Source = .initFinishSetup(&buffer_reader, &setup);
    try testing.expectEqual(@as(u32, 12101008), setup.release_number);
    try testing.expectEqual(x11.ResourceBase.fromInt(396361728), setup.resource_id_base);
    try testing.expectEqual(x11.ResourceMask.fromInt(0x1fffff), setup.resource_id_mask);
    try testing.expectEqual(@as(u32, 256), setup.motion_buffer_size);
    try testing.expectEqual(@as(u16, zigx_vendor.len), setup.vendor_len);
    try testing.expectEqual(@as(u16, 0xffff), setup.max_request_len);
    try testing.expectEqual(@as(u8, 2), setup.root_screen_count);
    try testing.expectEqual(@as(u8, test_data.formats.len), setup.format_count);
    try testing.expectEqual(x11.NonExhaustive(x11.ImageByteOrder).lsb_first, setup.image_byte_order);
    try testing.expectEqual(@as(u8, 0), setup.bitmap_format_bit_order);
    try testing.expectEqual(@as(u8, 32), setup.bitmap_format_scanline_unit);
    try testing.expectEqual(@as(u8, 32), setup.bitmap_format_scanline_pad);
    try testing.expectEqual(@as(u8, 8), setup.min_keycode);
    try testing.expectEqual(@as(u8, 255), setup.max_keycode);

    try testing.expectEqualSlices(u8, zigx_vendor, try source.takeReply(zigx_vendor.len));
    try source.replyDiscard(x11.pad4Len(@truncate(zigx_vendor.len)));

    for (test_data.formats) |expected| {
        var format: x11.Format = undefined;
        try source.readReply(std.mem.asBytes(&format));
        try testing.expectEqual(expected, format);
    }

    {
        var screen: x11.ScreenHeader = undefined;
        try source.readReply(std.mem.asBytes(&screen));
        try testing.expectEqual(x11.Window.fromInt(1971), screen.root);
        try testing.expectEqual(x11.Colormap.fromInt(32), screen.colormap);
        try testing.expectEqual(@as(u32, 0xffffff), screen.white_pixel);
        try testing.expectEqual(@as(u32, 0x000000), screen.black_pixel);
        try testing.expectEqual(@as(u32, 16416831), screen.input_masks);
        try testing.expectEqual(@as(u16, 3840), screen.pixel_width);
        try testing.expectEqual(@as(u16, 2160), screen.pixel_height);
        try testing.expectEqual(@as(u16, 1015), screen.mm_width);
        try testing.expectEqual(@as(u16, 571), screen.mm_height);
        try testing.expectEqual(@as(u16, 1), screen.min_installed_maps);
        try testing.expectEqual(@as(u16, 1), screen.max_installed_maps);
        try testing.expectEqual(x11.Visual.fromInt(33), screen.root_visual);
        try testing.expectEqual(@as(u8, 1), screen.backing_stores);
        try testing.expectEqual(@as(u8, 0), screen.save_unders);
        try testing.expectEqual(@as(u8, 24), screen.root_depth);
        try testing.expectEqual(@as(u8, 4), screen.allowed_depth_count);
        for (0..screen.allowed_depth_count) |depth_index| {
            var depth: x11.ScreenDepth = undefined;
            try source.readReply(std.mem.asBytes(&depth));
            try testing.expectEqual(test_data.depths[depth_index], depth);
            for (0..depth.visual_type_count) |visual_index| {
                var visual: x11.VisualType = undefined;
                try source.readReply(std.mem.asBytes(&visual));
                try test_data.expectVisual(depth, visual_index, visual);
            }
        }
    }
    {
        var screen: x11.ScreenHeader = undefined;
        try source.readReply(std.mem.asBytes(&screen));
        try testing.expectEqual(x11.Window.fromInt(1972), screen.root);
        try testing.expectEqual(x11.Colormap.fromInt(32), screen.colormap);
        try testing.expectEqual(@as(u32, 0xffffff), screen.white_pixel);
        try testing.expectEqual(@as(u32, 0x000000), screen.black_pixel);
        try testing.expectEqual(@as(u32, 16416831), screen.input_masks);
        try testing.expectEqual(@as(u16, 1920), screen.pixel_width);
        try testing.expectEqual(@as(u16, 1080), screen.pixel_height);
        try testing.expectEqual(@as(u16, 1015), screen.mm_width);
        try testing.expectEqual(@as(u16, 571), screen.mm_height);
        try testing.expectEqual(@as(u16, 1), screen.min_installed_maps);
        try testing.expectEqual(@as(u16, 1), screen.max_installed_maps);
        try testing.expectEqual(x11.Visual.fromInt(33), screen.root_visual);
        try testing.expectEqual(@as(u8, 1), screen.backing_stores);
        try testing.expectEqual(@as(u8, 0), screen.save_unders);
        try testing.expectEqual(@as(u8, 24), screen.root_depth);
        try testing.expectEqual(@as(u8, 4), screen.allowed_depth_count);
        for (0..screen.allowed_depth_count) |depth_index| {
            var depth: x11.ScreenDepth = undefined;
            try source.readReply(std.mem.asBytes(&depth));
            try testing.expectEqual(test_data.depths[depth_index], depth);
            for (0..depth.visual_type_count) |visual_index| {
                var visual: x11.VisualType = undefined;
                try source.readReply(std.mem.asBytes(&visual));
                try test_data.expectVisual(depth, visual_index, visual);
            }
        }
    }
    try testing.expectEqual(0, source.replyRemainingSize());
}

test "VisualType.findMatchingVisualType" {
    const buffer = setupReply(&test_data.serialized, .{
        .vendor = zigx_vendor,
    }, .{
        .root_screen_count = 2,
        .format_count = 4,
    });
    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    const setup = try x11.readSetupSuccess(&buffer_reader);
    var source: x11.Source = .initFinishSetup(&buffer_reader, &setup);
    try testing.expectEqualSlices(u8, zigx_vendor, try source.takeReply(zigx_vendor.len));
    try source.replyDiscard(x11.pad4Len(@truncate(zigx_vendor.len)));
    for (0..setup.format_count) |_| {
        var format: x11.Format = undefined;
        try source.readReply(std.mem.asBytes(&format));
    }

    // const screens = try connect_setup_stub.getScreens(allocator);
    // const matching_visual_type_24 = try screens[0].findMatchingVisualType(24, .direct_color, allocator);
    // try testing.expectEqual(x11.Visual.fromInt(1946), matching_visual_type_24.id);
    // try testing.expectEqual(x11.VisualType.Class.direct_color, matching_visual_type_24.class);

    // const matching_visual_type_32 = try screens[0].findMatchingVisualType(32, .true_color, allocator);
    // try testing.expectEqual(x11.Visual.fromInt(124), matching_visual_type_32.id);
    // try testing.expectEqual(x11.VisualType.Class.true_color, matching_visual_type_32.class);

    // const depth_that_does_not_exist: u8 = 255;
    // const visual_type_not_found_result = screens[0].findMatchingVisualType(depth_that_does_not_exist, .static_color, allocator);
    // try testing.expectError(error.VisualTypeNotFound, visual_type_not_found_result);
}

test "minimal setup reply (1 format, 1 screen, 1 depth, 1 visual)" {
    // A minimal X server with just one format, one screen, one depth, one visual.
    const minimal_serialized = comptime std.mem.toBytes(x11.Format{
        .depth = 24,
        .bits_per_pixel = 32,
        .scanline_pad = 32,
        ._ = .{ 0, 0, 0, 0, 0 },
    }) ++ std.mem.toBytes(x11.ScreenHeader{
        .root = @fromBackingInt(@intCast(1)),
        .colormap = @fromBackingInt(@intCast(2)),
        .white_pixel = 0x00ffffff,
        .black_pixel = 0,
        .input_masks = 0,
        .pixel_width = 800,
        .pixel_height = 600,
        .mm_width = 200,
        .mm_height = 150,
        .min_installed_maps = 1,
        .max_installed_maps = 1,
        .root_visual = @fromBackingInt(@intCast(33)),
        .backing_stores = 0,
        .save_unders = 0,
        .root_depth = 24,
        .allowed_depth_count = 1,
    }) ++ std.mem.toBytes(x11.ScreenDepth{
        .depth = 24,
        .unused0 = 0,
        .visual_type_count = 1,
        .unused1 = 0,
    }) ++ std.mem.toBytes(x11.VisualType{
        .id = @fromBackingInt(@intCast(33)),
        .class = @fromBackingInt(@intCast(@backingInt(x11.VisualType.Class.true_color))),
        .bits_per_rgb_value = 8,
        .colormap_entries = 256,
        .red_mask = 0x00ff0000,
        .green_mask = 0x0000ff00,
        .blue_mask = 0x000000ff,
        .unused = 0,
    });

    const buffer = setupReply(&minimal_serialized, .{
        .vendor = "test",
    }, .{
        .root_screen_count = 1,
        .format_count = 1,
    });
    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    const setup = try x11.readSetupSuccess(&buffer_reader);
    var source: x11.Source = .initFinishSetup(&buffer_reader, &setup);

    var reader: x11.SetupReader = .init(&setup);
    while (try reader.next(&source)) |_| {}
}

test "setup reply with only the bytes Setup.required counts" {
    const serialized = comptime std.mem.toBytes(x11.Format{
        .depth = 24,
        .bits_per_pixel = 32,
        .scanline_pad = 32,
        ._ = .{ 0, 0, 0, 0, 0 },
    }) ++ std.mem.toBytes(x11.ScreenHeader{
        .root = @fromBackingInt(@intCast(1)),
        .colormap = @fromBackingInt(@intCast(2)),
        .white_pixel = 0x00ffffff,
        .black_pixel = 0,
        .input_masks = 0,
        .pixel_width = 800,
        .pixel_height = 600,
        .mm_width = 200,
        .mm_height = 150,
        .min_installed_maps = 1,
        .max_installed_maps = 1,
        .root_visual = @fromBackingInt(@intCast(33)),
        .backing_stores = 0,
        .save_unders = 0,
        .root_depth = 24,
        .allowed_depth_count = 0,
    });

    const buffer = setupReply(&serialized, .{
        .vendor = "test",
    }, .{
        .root_screen_count = 1,
        .format_count = 1,
    });
    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    const setup = try x11.readSetupSuccess(&buffer_reader);
    var source: x11.Source = .initFinishSetup(&buffer_reader, &setup);

    var reader: x11.SetupReader = .init(&setup);
    while (try reader.next(&source)) |_| {}
}

fn testScreenHeader(allowed_depth_count: u8) x11.ScreenHeader {
    return .{
        .root = @fromBackingInt(@intCast(1)),
        .colormap = @fromBackingInt(@intCast(2)),
        .white_pixel = 0x00ffffff,
        .black_pixel = 0,
        .input_masks = 0,
        .pixel_width = 800,
        .pixel_height = 600,
        .mm_width = 200,
        .mm_height = 150,
        .min_installed_maps = 1,
        .max_installed_maps = 1,
        .root_visual = @fromBackingInt(@intCast(33)),
        .backing_stores = 0,
        .save_unders = 0,
        .root_depth = 24,
        .allowed_depth_count = allowed_depth_count,
    };
}
fn testScreenDepth(depth: u8, visual_type_count: u16) x11.ScreenDepth {
    return .{ .depth = depth, .unused0 = 0, .visual_type_count = visual_type_count, .unused1 = 0 };
}
fn testVisual(id: u32) x11.VisualType {
    return .{
        .id = @fromBackingInt(@intCast(id)),
        .class = .true_color,
        .bits_per_rgb_value = 8,
        .colormap_entries = 256,
        .red_mask = 0x00ff0000,
        .green_mask = 0x0000ff00,
        .blue_mask = 0x000000ff,
        .unused = 0,
    };
}
fn testFormat(depth: u8, bits_per_pixel: u8) x11.Format {
    return .{ .depth = depth, .bits_per_pixel = bits_per_pixel, .scanline_pad = 32, ._ = .{ 0, 0, 0, 0, 0 } };
}

test "SetupReader returns every part in order" {
    const serialized = comptime std.mem.toBytes(testFormat(24, 32)) ++
        std.mem.toBytes(testFormat(32, 32)) ++
        std.mem.toBytes(testScreenHeader(2)) ++
        std.mem.toBytes(testScreenDepth(24, 2)) ++
        std.mem.toBytes(testVisual(33)) ++
        std.mem.toBytes(testVisual(34)) ++
        std.mem.toBytes(testScreenDepth(32, 1)) ++
        std.mem.toBytes(testVisual(35)) ++
        std.mem.toBytes(testScreenHeader(0));

    const buffer = setupReply(&serialized, .{
        .vendor = "zigx!",
    }, .{
        .root_screen_count = 2,
        .format_count = 2,
    });
    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    const setup = try x11.readSetupSuccess(&buffer_reader);
    var source: x11.Source = .initFinishSetup(&buffer_reader, &setup);

    var reader: x11.SetupReader = .init(&setup);
    {
        const item = (try reader.next(&source)).?;
        try testing.expectEqual(5, item.vendor.len);
        // read only part of the vendor, next() discards the rest and its padding
        try testing.expectEqualSlices(u8, "zi", try source.takeReply(2));
    }
    {
        const f = (try reader.next(&source)).?.format;
        try testing.expectEqual(0, f.index);
        try testing.expectEqual(24, f.format.depth);
    }
    {
        const f = (try reader.next(&source)).?.format;
        try testing.expectEqual(1, f.index);
        try testing.expectEqual(32, f.format.depth);
    }
    {
        const s = (try reader.next(&source)).?.screen;
        try testing.expectEqual(0, s.index);
        try testing.expectEqual(2, s.header.allowed_depth_count);
    }
    {
        const d = (try reader.next(&source)).?.depth;
        try testing.expectEqual(0, d.screen_index);
        try testing.expectEqual(0, d.index);
        try testing.expectEqual(24, d.header.depth);
    }
    for ([_]u32{ 33, 34 }, 0..) |id, index| {
        const v = (try reader.next(&source)).?.visual;
        try testing.expectEqual(0, v.screen_index);
        try testing.expectEqual(0, v.depth_index);
        try testing.expectEqual(24, v.depth);
        try testing.expectEqual(index, v.index);
        try testing.expectEqual(id, @backingInt(v.visual.id));
    }
    {
        const d = (try reader.next(&source)).?.depth;
        try testing.expectEqual(0, d.screen_index);
        try testing.expectEqual(1, d.index);
        try testing.expectEqual(32, d.header.depth);
    }
    {
        const v = (try reader.next(&source)).?.visual;
        try testing.expectEqual(0, v.screen_index);
        try testing.expectEqual(1, v.depth_index);
        try testing.expectEqual(32, v.depth);
        try testing.expectEqual(0, v.index);
        try testing.expectEqual(35, @backingInt(v.visual.id));
    }
    {
        const s = (try reader.next(&source)).?.screen;
        try testing.expectEqual(1, s.index);
        try testing.expectEqual(0, s.header.allowed_depth_count);
    }
    try testing.expectEqual(null, try reader.next(&source));
    // does nothing once next() has returned null
    try reader.discardRemaining(&source);
}

test "SetupReader.discardRemaining" {
    const serialized = comptime std.mem.toBytes(testFormat(24, 32)) ++
        std.mem.toBytes(testScreenHeader(1)) ++
        std.mem.toBytes(testScreenDepth(24, 1)) ++
        std.mem.toBytes(testVisual(33));
    const buffer = setupReply(&serialized, .{
        .vendor = "test",
    }, .{
        .root_screen_count = 1,
        .format_count = 1,
    });
    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    const setup = try x11.readSetupSuccess(&buffer_reader);
    var source: x11.Source = .initFinishSetup(&buffer_reader, &setup);

    var reader: x11.SetupReader = .init(&setup);
    try testing.expect((try reader.next(&source)).? == .vendor);
    try testing.expect((try reader.next(&source)).? == .format);
    try testing.expect((try reader.next(&source)).? == .screen);
    try reader.discardRemaining(&source);
    try testing.expectEqual(0, source.replyRemainingSize());
    try testing.expectEqual(0, buffer_reader.bufferedLen());
}

fn takeXauthEntry(reader: *x11.AuthReader) error{ ReadFailed, EndOfStream }!?Auth {
    const family = (try reader.takeFamily()) orelse return null;
    const addr_len = try reader.takeDynamicLen(.addr);
    const addr = try reader.takeDynamic(addr_len);
    const display_num_len = try reader.takeDynamicLen(.display_num);
    const display_num = try reader.takeDynamic(display_num_len);
    const name_len = try reader.takeDynamicLen(.name);
    const name = try reader.takeDynamic(name_len);
    const data_len = try reader.takeDynamicLen(.data);
    const data = try reader.takeDynamic(data_len);
    return .{
        .family = family,
        .addr = addr,
        .display_num = display_num,
        .name = name,
        .data = data,
    };
}

fn testXauth(comptime entries: []const Auth) !void {
    const total_size = comptime blk: {
        var total: usize = 0;
        for (entries) |entry| {
            total += entry.size();
        }
        break :blk total;
    };
    var buffer: [total_size]u8 = undefined;
    {
        var offset: usize = 0;
        for (entries) |entry| {
            const entry_size = entry.size();
            entry.serialize(buffer[offset..][0..entry_size]);
            offset += entry_size;
        }
        std.debug.assert(offset == total_size);
    }

    var buffer_reader: std.Io.Reader = .fixed(&buffer);
    var reader: x11.AuthReader = .{ .reader = &buffer_reader };
    for (entries) |entry| {
        const parsed = try takeXauthEntry(&reader);
        try entry.expectEqual(parsed.?);
    }
    try testing.expectEqual(null, try takeXauthEntry(&reader));
}

const Auth = struct {
    family: x11.AuthFamily,
    addr: []const u8,
    display_num: []const u8,
    name: []const u8,
    data: []const u8,
    pub fn size(self: Auth) usize {
        return 10 + self.addr.len + self.display_num.len + self.name.len + self.data.len;
    }
    pub fn serialize(self: Auth, buf: []u8) void {
        std.debug.assert(buf.len == self.size());
        std.mem.writeInt(u16, buf[0..2], @backingInt(self.family), .big);
        var i: usize = 2;
        inline for (&.{ self.addr, self.display_num, self.name, self.data }) |data| {
            std.mem.writeInt(u16, buf[i..][0..2], @intCast(data.len), .big);
            i += 2;
            @memcpy(buf[i..][0..data.len], data);
            i += data.len;
        }
        std.debug.assert(i == buf.len);
    }
    pub fn expectEqual(self: Auth, other: Auth) !void {
        try std.testing.expectEqual(self.family, other.family);
        try std.testing.expectEqualSlices(u8, self.addr, other.addr);
        try std.testing.expectEqualSlices(u8, self.display_num, other.display_num);
        try std.testing.expectEqualSlices(u8, self.name, other.name);
        try std.testing.expectEqualSlices(u8, self.data, other.data);
    }
};

test "xauth reader" {
    try testXauth(&[_]Auth{ .{
        .family = .inet,
        .addr = &[_]u8{ 127, 0, 0, 1 },
        .display_num = "123",
        .name = "",
        .data = "",
    }, .{
        .family = .inet6,
        .addr = &[_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 },
        .display_num = ":567.8",
        .name = "",
        .data = "",
    }, .{
        .family = @fromBackingInt(@intCast(1)),
        .addr = "a random address",
        .display_num = "some kind of display num",
        .name = "just a random name to test",
        .data = "this is the good data oh yeah",
    } });
}

test "discardRemaining after kind" {
    for (0..256) |kind| {
        var buffer: [32]u8 = @splat(0);
        buffer[0] = @intCast(kind);
        var buffer_reader: std.Io.Reader = .fixed(&buffer);
        var source: x11.Source = .initAfterSetup(&buffer_reader);
        try source.discardRemaining(); // should do nothing
        std.debug.assert(source.state == .kind);
        try std.testing.expectEqual(
            x11.ServerMsgKind.fromU7(@truncate(kind)),
            try source.readKind(),
        );
        try source.discardRemaining();
        std.debug.assert(source.state == .kind);
    }
}

test "discardRemaining after read2" {
    for (0..256) |kind| {
        var buffer: [32]u8 = @splat(0);
        buffer[0] = @intCast(kind);
        var buffer_reader: std.Io.Reader = .fixed(&buffer);
        var source: x11.Source = .initAfterSetup(&buffer_reader);
        try source.discardRemaining(); // should do nothing
        std.debug.assert(source.state == .kind);
        const kind_enum = try source.readKind();
        try std.testing.expectEqual(
            x11.ServerMsgKind.fromU7(@truncate(kind)),
            kind_enum,
        );
        switch (@as(x11.ServerMsgCategory, kind_enum)) {
            inline else => |kind_ct| {
                _ = try source.read2(kind_ct);
            },
        }
        try source.discardRemaining();
        std.debug.assert(source.state == .kind);
    }
}
test "sendEvent" {
    for (0..256) |kind| {
        var buffer: [32]u8 = @splat(0);
        buffer[0] = @intCast(kind);
        var buffer_reader: std.Io.Reader = .fixed(&buffer);
        var source: x11.Source = .initAfterSetup(&buffer_reader);
        _ = try source.readKind();
        try std.testing.expectEqual(kind >= 0x80, source.sendEvent());
    }
}
/// A reply to the first request, with the given values after its 32-byte header.
fn replyBytes(flexible: u8, comptime T: type, comptime values: []const T) [32 + values.len * @sizeOf(T)]u8 {
    var reply: [32 + values.len * @sizeOf(T)]u8 = undefined;
    reply[0] = 1; // reply
    reply[1] = flexible;
    std.mem.writeInt(u16, reply[2..4], 1, builtin.cpu.arch.endian()); // sequence
    std.mem.writeInt(u32, reply[4..8], @divExact(values.len * @sizeOf(T), 4), builtin.cpu.arch.endian());
    for (values, 0..) |value, i| {
        std.mem.writeInt(T, reply[32 + @sizeOf(T) * i ..][0..@sizeOf(T)], value, builtin.cpu.arch.endian());
    }
    return reply;
}
fn readKeymap(keysyms_per_keycode: u8, comptime keysyms: []const u32) !x11.keymap.Full {
    var request_buffer: [8]u8 = undefined;
    var request_writer: std.Io.Writer = .fixed(&request_buffer);
    var sink: x11.RequestSink = .{ .writer = &request_writer };
    var reply = replyBytes(keysyms_per_keycode, u32, keysyms);
    var reply_reader: std.Io.Reader = .fixed(&reply);
    var source: x11.Source = .initAfterSetup(&reply_reader);
    const max_keycode: u8 = @intCast(7 + @divExact(keysyms.len, keysyms_per_keycode));
    return .initSynchronous(&sink, &source, try .init(8, max_keycode));
}
fn readModifierMap(keycodes_per_modifier: u8, comptime keycodes: []const u8) !x11.keymap.ModifierMap {
    var request_buffer: [4]u8 = undefined;
    var request_writer: std.Io.Writer = .fixed(&request_buffer);
    var sink: x11.RequestSink = .{ .writer = &request_writer };
    var reply = replyBytes(keycodes_per_modifier, u8, keycodes);
    var reply_reader: std.Io.Reader = .fixed(&reply);
    var source: x11.Source = .initAfterSetup(&reply_reader);
    return .initSynchronous(&sink, &source);
}
const ks = struct {
    const A = 0x41;
    const a = 0x61;
    const one = 0x31;
    const exclam = 0x21;
    const cyrillic_EF = 0x6e6;
    const cyrillic_ef = 0x6c6;
    const escape = 0xff1b;
    const f1 = 0xffbe;
    const kp_home = 0xff95;
    const kp_7 = 0xffb7;
    const mode_switch = 0xff7e;
    const num_lock = 0xff7f;
    const caps_lock = 0xffe5;
    const shift_lock = 0xffe6;
    const iso_lock = 0xfe01;
    const idotless = 0x2b9;
    // in the vendor keypad range
    const vendor_kp = 0x1100ff01;
    const void_symbol = 0xffffff;
    // Escape in its low 16 bits
    const xf86_search = 0x1008ff1b;
};
const mod_shift: u8 = 0x01;
const mod_lock: u8 = 0x02;
const mod_mod1: u8 = 0x08;
const mod_mod2: u8 = 0x10;
const mod_mod5: u8 = 0x80;

fn expectKeysyms(expected: [4]u32, actual: [4]x11.charset.Combined) !void {
    for (expected, actual) |e, a| try testing.expectEqual(e, @backingInt(a));
}

test "keymap.Full keeps 32-bit keysyms" {
    const keymap = try readKeymap(4, &.{ ks.xf86_search, 0x1000101, ks.escape, ks.a });
    try expectKeysyms(.{ ks.xf86_search, 0x1000101, ks.escape, ks.a }, keymap.array[0]);
}

test "keymap.Full fills in short lists and groups" {
    const keymap = try readKeymap(5, &.{
        ks.a,        0,         0,              0, 0,
        ks.one,      ks.exclam, 0,              0, 0,
        ks.a,        ks.A,      ks.cyrillic_ef, 0, 0,
        ks.escape,   0,         0,              0, ks.f1,
        0,           0,         0,              0, 0,
        ks.num_lock, 0,         0,              0, ks.mode_switch,
        ks.iso_lock, 0,         0,              0, 0,
    });
    try expectKeysyms(.{ ks.a, ks.A, ks.a, ks.A }, keymap.array[0]);
    try expectKeysyms(.{ ks.one, ks.exclam, ks.one, ks.exclam }, keymap.array[1]);
    try expectKeysyms(.{ ks.a, ks.A, ks.cyrillic_ef, ks.cyrillic_EF }, keymap.array[2]);
    try expectKeysyms(.{ ks.escape, ks.escape, 0, 0 }, keymap.array[3]);
    try expectKeysyms(.{ 0, 0, 0, 0 }, keymap.array[4]);
    try testing.expectEqual(x11.keymap.Full.Roles{}, keymap.roles[0]);
    try testing.expectEqual(x11.keymap.Full.Roles{ .num_lock = true, .mode_switch = true }, keymap.roles[5]);
    try testing.expectEqual(x11.keymap.Full.Roles{ .caps_lock = true }, keymap.roles[6]);
}

test "keymap.ModifierMap" {
    const map = try readModifierMap(2, &.{
        50, 62, // Shift
        66, 0, // Lock
        37, 105, // Control
        64, 0, // Mod1
        77, 0, // Mod2
        0, 0, // Mod3
        133, 64, // Mod4
        203, 0, // Mod5
    });
    try testing.expectEqual(mod_shift, map.keycode_modifiers[50 - 8]);
    try testing.expectEqual(mod_shift, map.keycode_modifiers[62 - 8]);
    try testing.expectEqual(mod_lock, map.keycode_modifiers[66 - 8]);
    try testing.expectEqual(0x04, map.keycode_modifiers[105 - 8]);
    try testing.expectEqual(mod_mod1 | 0x40, map.keycode_modifiers[64 - 8]);
    try testing.expectEqual(mod_mod2, map.keycode_modifiers[77 - 8]);
    try testing.expectEqual(mod_mod5, map.keycode_modifiers[203 - 8]);
    try testing.expectEqual(0, map.keycode_modifiers[9 - 8]);
}

test "keymap.Modifiers" {
    var keymap: x11.keymap.Full = .{ .array = @splat(@splat(.void)), .roles = @splat(.{}) };
    var map: x11.keymap.ModifierMap = .{ .keycode_modifiers = @splat(0) };
    keymap.roles[0] = .{ .mode_switch = true };
    map.keycode_modifiers[0] = mod_mod5 | 0x20;
    keymap.roles[1] = .{ .num_lock = true };
    map.keycode_modifiers[1] = mod_mod2;
    // only Mod1 to Mod5 can be NumLock
    keymap.roles[2] = .{ .num_lock = true };
    map.keycode_modifiers[2] = mod_shift;
    // Lock isn't CapsLock when Caps_Lock isn't attached to it
    keymap.roles[3] = .{ .caps_lock = true };
    map.keycode_modifiers[3] = mod_mod1;
    try testing.expectEqual(x11.keymap.Modifiers{ .group = mod_mod5 | 0x20, .num_lock = mod_mod2, .lock = .none }, x11.keymap.Modifiers.init(&keymap, &map));

    keymap.roles[4] = .{ .shift_lock = true };
    map.keycode_modifiers[4] = mod_lock;
    try testing.expectEqual(.shift_lock, x11.keymap.Modifiers.init(&keymap, &map).lock);
    // CapsLock wins, before or after ShiftLock
    for ([_]usize{ 3, 5 }) |index| {
        keymap.roles[index] = .{ .caps_lock = true };
        map.keycode_modifiers[index] = mod_lock;
        try testing.expectEqual(.caps_lock, x11.keymap.Modifiers.init(&keymap, &map).lock);
        map.keycode_modifiers[index] = 0;
    }
}

test "keymap.Full.getKeysym" {
    var keymap: x11.keymap.Full = .{ .array = @splat(@splat(.void)), .roles = @splat(.{}) };
    for ([_][4]u32{
        .{ ks.a, ks.A, ks.cyrillic_ef, ks.cyrillic_EF },
        .{ ks.kp_home, ks.kp_7, ks.kp_home, ks.kp_7 },
        .{ ks.one, ks.exclam, ks.one, ks.exclam },
        .{ ks.void_symbol, ks.void_symbol, ks.void_symbol, ks.void_symbol },
        .{ ks.idotless, ks.A + 8, ks.idotless, ks.A + 8 },
        .{ ks.kp_home, ks.vendor_kp, ks.kp_home, ks.vendor_kp },
    }, 0..) |keysyms, i| {
        for (keysyms, 0..) |keysym, j| keymap.array[i][j] = @fromBackingInt(keysym);
    }
    const Case = struct { keycode: u8, state: u8, lock: x11.keymap.Modifiers.Lock, expected: u32 };
    for ([_]Case{
        .{ .keycode = 8, .state = 0, .lock = .caps_lock, .expected = ks.a },
        .{ .keycode = 8, .state = mod_shift, .lock = .caps_lock, .expected = ks.A },
        .{ .keycode = 8, .state = mod_mod5, .lock = .caps_lock, .expected = ks.cyrillic_ef },
        .{ .keycode = 8, .state = mod_mod5 | mod_shift, .lock = .caps_lock, .expected = ks.cyrillic_EF },
        // only the group modifier selects group 2
        .{ .keycode = 8, .state = mod_mod1, .lock = .caps_lock, .expected = ks.a },
        .{ .keycode = 8, .state = mod_mod2, .lock = .caps_lock, .expected = ks.a },
        .{ .keycode = 8, .state = mod_lock, .lock = .caps_lock, .expected = ks.A },
        .{ .keycode = 8, .state = mod_lock | mod_shift, .lock = .caps_lock, .expected = ks.A },
        .{ .keycode = 8, .state = mod_lock | mod_mod5, .lock = .caps_lock, .expected = ks.cyrillic_EF },
        .{ .keycode = 10, .state = mod_lock, .lock = .caps_lock, .expected = ks.one },
        .{ .keycode = 10, .state = mod_lock | mod_shift, .lock = .caps_lock, .expected = ks.exclam },
        .{ .keycode = 8, .state = mod_lock, .lock = .shift_lock, .expected = ks.A },
        .{ .keycode = 10, .state = mod_lock, .lock = .shift_lock, .expected = ks.exclam },
        .{ .keycode = 10, .state = mod_lock | mod_shift, .lock = .shift_lock, .expected = ks.exclam },
        .{ .keycode = 8, .state = mod_lock, .lock = .none, .expected = ks.a },
        .{ .keycode = 10, .state = mod_lock, .lock = .none, .expected = ks.one },
        .{ .keycode = 9, .state = 0, .lock = .caps_lock, .expected = ks.kp_home },
        .{ .keycode = 9, .state = mod_shift, .lock = .caps_lock, .expected = ks.kp_7 },
        .{ .keycode = 9, .state = mod_mod2, .lock = .caps_lock, .expected = ks.kp_7 },
        .{ .keycode = 9, .state = mod_mod2 | mod_shift, .lock = .caps_lock, .expected = ks.kp_home },
        .{ .keycode = 9, .state = mod_mod2 | mod_lock, .lock = .caps_lock, .expected = ks.kp_7 },
        .{ .keycode = 9, .state = mod_mod2 | mod_lock, .lock = .shift_lock, .expected = ks.kp_home },
        // idotless has no case pair, CapsLock gives its key's I
        .{ .keycode = 12, .state = 0, .lock = .caps_lock, .expected = ks.idotless },
        .{ .keycode = 12, .state = mod_lock, .lock = .caps_lock, .expected = ks.A + 8 },
        .{ .keycode = 12, .state = mod_lock | mod_shift, .lock = .caps_lock, .expected = ks.A + 8 },
        .{ .keycode = 13, .state = 0, .lock = .caps_lock, .expected = ks.kp_home },
        .{ .keycode = 13, .state = mod_mod2, .lock = .caps_lock, .expected = ks.vendor_kp },
        // VoidSymbol is NoSymbol
        .{ .keycode = 11, .state = 0, .lock = .caps_lock, .expected = 0 },
    }) |case| {
        const modifiers: x11.keymap.Modifiers = .{ .group = mod_mod5, .num_lock = mod_mod2, .lock = case.lock };
        const state: x11.KeyButtonMask = @bitCast(@as(u16, case.state));
        const keysym = try keymap.getKeysym(case.keycode, state, modifiers);
        testing.expectEqual(case.expected, @backingInt(keysym)) catch |err| {
            std.debug.print("keycode {} state 0x{x} lock {t}\n", .{ case.keycode, case.state, case.lock });
            return err;
        };
    }
    try testing.expectError(error.KeycodeTooSmall, keymap.getKeysym(7, @bitCast(@as(u16, 0)), .{ .group = 0, .num_lock = 0, .lock = .none }));
}

test "keymap.convertCase" {
    for ([_][3]u32{
        .{ ks.a, ks.a, ks.A },
        .{ ks.A, ks.a, ks.A },
        .{ ks.one, ks.one, ks.one },
        .{ 0xc0, 0xe0, 0xc0 }, // Agrave
        .{ 0xff, 0xff, 0x13be }, // ydiaeresis, Ydiaeresis
        .{ 0xb5, 0xb5, 0x7cc }, // mu, Greek_MU
        .{ 0xdf, 0xdf, 0x1001e9e }, // ssharp, U+1E9E
        .{ 0x1a1, 0x1b1, 0x1a1 }, // Aogonek
        .{ 0x1b3, 0x1b3, 0x1a3 }, // lstroke
        .{ 0x2a1, 0x2b1, 0x2a1 }, // Hstroke
        .{ 0x3bd, 0x3bf, 0x3bd }, // ENG
        .{ ks.cyrillic_ef, ks.cyrillic_ef, ks.cyrillic_EF },
        .{ 0x6b1, 0x6a1, 0x6b1 }, // Serbian_DJE
        .{ 0x7f3, 0x7f3, 0x7d2 }, // Greek_finalsmallsigma, Greek_SIGMA
        .{ 0x7b6, 0x7b6, 0x7b6 }, // Greek_iotaaccentdieresis
        .{ 0x13bc, 0x13bd, 0x13bc }, // OE
        .{ 0x13be, 0xff, 0x13be }, // Ydiaeresis
        .{ 0x1000101, 0x1000101, 0x1000100 }, // U+0101
        .{ 0x1000130, ks.a + 8, 0x1000130 }, // U+0130, i
        .{ 0x1001e9e, 0xdf, 0x1001e9e }, // U+1E9E, ssharp
        .{ 0x10003c3, 0x10003c3, 0x10003a3 }, // U+03C3
        .{ 0x1010400, 0x1010428, 0x1010400 }, // U+10400
        .{ ks.escape, ks.escape, ks.escape },
        .{ ks.xf86_search, ks.xf86_search, ks.xf86_search },
    }) |case| {
        const result = x11.keymap.convertCase(@fromBackingInt(case[0]));
        testing.expectEqual(case[1], @backingInt(result.lower)) catch |err| {
            std.debug.print("lower of 0x{x}\n", .{case[0]});
            return err;
        };
        testing.expectEqual(case[2], @backingInt(result.upper)) catch |err| {
            std.debug.print("upper of 0x{x}\n", .{case[0]});
            return err;
        };
    }
}

test "KeyboardMappingIterator keeps 32-bit keysyms" {
    const keysyms = [_]u32{ ks.xf86_search, 0x1000101, ks.escape, ks.a };
    var request_buffer: [8]u8 = undefined;
    var request_writer: std.Io.Writer = .fixed(&request_buffer);
    var sink: x11.RequestSink = .{ .writer = &request_writer };
    var reply = replyBytes(keysyms.len, u32, &keysyms);
    var reply_reader: std.Io.Reader = .fixed(&reply);
    var source: x11.Source = .initAfterSetup(&reply_reader);
    var it = try x11.synchronousGetKeyboardMapping(&sink, &source, try .init(8, 8));
    const syms = try it.readSyms(&source);
    try testing.expectEqual(keysyms.len, syms.len);
    for (keysyms, syms) |expected, sym| {
        try testing.expectEqual(expected, @backingInt(sym));
    }
}

test "ChangeKeyboardMapping" {
    var request_buffer: [24]u8 = undefined;
    var request_writer: std.Io.Writer = .fixed(&request_buffer);
    var sink: x11.RequestSink = .{ .writer = &request_writer };
    var syms: [keymap_keysyms.len]x11.charset.Combined = undefined;
    for (&syms, keymap_keysyms) |*sym, keysym| sym.* = @fromBackingInt(keysym);
    // 2 keycodes of 2 keysyms each
    try sink.ChangeKeyboardMapping(8, 2, &syms);
    try testing.expectEqual(1, sink.sequence);
    var expected: [24]u8 = undefined;
    expected[0] = 100; // opcode
    expected[1] = 2; // keycode count
    std.mem.writeInt(u16, expected[2..4], expected.len / 4, builtin.cpu.arch.endian());
    expected[4] = 8; // first keycode
    expected[5] = 2; // keysyms per keycode
    expected[6] = 0; // unused
    expected[7] = 0; // unused
    for (keymap_keysyms, 0..) |keysym, i| {
        std.mem.writeInt(u32, expected[8 + 4 * i ..][0..4], keysym, builtin.cpu.arch.endian());
    }
    try testing.expectEqualSlices(u8, &expected, request_writer.buffered());
}

test "Combined.charset" {
    try testing.expectEqual(x11.charset.Charset.keyboard, x11.charset.Combined.kbd_escape.charset());
    try testing.expectEqual(null, @as(x11.charset.Combined, @fromBackingInt(0x1008ff1b)).charset());
}

test "readFmt" {
    for (0..256) |kind| {
        var buffer: [32]u8 = @splat(0);
        buffer[0] = @intCast(kind);
        var buffer_reader: std.Io.Reader = .fixed(&buffer);
        var source: x11.Source = .initAfterSetup(&buffer_reader);
        var fmt_buf: [1000]u8 = undefined;
        var maybe_read_error: ?x11.ReadError = null;
        _ = try std.fmt.bufPrint(&fmt_buf, "{f}", .{source.readFmt(&maybe_read_error)});
        if (maybe_read_error) |e| return e;
        std.debug.assert(source.state == .kind);
    }
}

test "calcScanline" {
    // Bitmap: 16 bits wide, no left pad
    // 16 bits padded to 32 bits = 4 bytes per scanline
    try std.testing.expectEqual(@as(u32, 4), x11.calcScanline(.@"32", 1, 16, .{ .bit_or_xy = 0 }));
    // Bitmap: 10 bits wide, 2 bits left pad = 12 bits total
    // 12 bits padded to 32 bits = 4 bytes per scanline
    try std.testing.expectEqual(@as(u32, 4), x11.calcScanline(.@"32", 1, 10, .{ .bit_or_xy = 2 }));
    // Bitmap: 17 bits wide, no left pad
    // 17 bits padded to 32 bits = 4 bytes per scanline (fits in one 32-bit unit)
    try std.testing.expectEqual(@as(u32, 4), x11.calcScanline(.@"32", 1, 17, .{ .bit_or_xy = 0 }));
    // Bitmap: 8 bits wide with 8-bit padding
    // 8 bits padded to 8 bits = 1 byte
    try std.testing.expectEqual(@as(u32, 1), x11.calcScanline(.@"8", 1, 8, .{ .bit_or_xy = 0 }));

    // 16 pixels * 1 byte = 16 bytes = 128 bits
    // Padded to 32 bits: ((128 + 32 - 1) / 32) * 4 = 4 * 4 = 16 bytes
    try std.testing.expectEqual(@as(u32, 16), x11.calcScanline(.@"32", 8, 16, .z_pixmap));

    // 10 pixels * 1 byte = 10 bytes = 80 bits
    // Padded to 32 bits: ((80 + 32 - 1) / 32) * 4 = 3 * 4 = 12 bytes
    try std.testing.expectEqual(@as(u32, 12), x11.calcScanline(.@"32", 8, 10, .z_pixmap));

    // 100 pixels * 4 bytes = 400 bytes = 3200 bits
    // Padded to 32 bits: ((3200 + 32 - 1) / 32) * 4 = 100 * 4 = 400 bytes
    try std.testing.expectEqual(@as(u32, 400), x11.calcScanline(.@"32", 24, 100, .z_pixmap));
}

// ensures that the u18 return type for calcScanline doesn't overflow
test "max calcScanline" {
    for (std.enums.values(x11.ScanlinePad)) |pad| {
        try std.testing.expectEqual(
            @as(u18, 262140),
            x11.calcScanline(pad, 0xff, 0xffff, .z_pixmap),
        );
        try std.testing.expectEqual(
            @as(u18, 8224),
            x11.calcScanline(pad, 0xff, 0xffff, .{ .bit_or_xy = 0xff }),
        );
    }
}

test "DisplayEnv.init and getDisplay" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const block = [_:null]?[*:0]const u8{ "HOME=/h", "DISPLAY=:1" };
    var buf: [0]u8 = undefined;
    try testing.expectEqualStrings(":1", (try x11.getDisplay(.init(.{ .block = .{ .slice = &block } }), &buf)).string.?);
    try testing.expectEqual(null, (try x11.getDisplay(.init(.{ .block = .empty }), &buf)).string);
}

test "AuthEnv.init" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const both = [_:null]?[*:0]const u8{ "HOME=/h", "XAUTHORITY=/x" };
    try testing.expectEqualStrings("/x", x11.AuthEnv.init(.{ .block = .{ .slice = &both } }).data.XAUTHORITY);
    const empty_xauthority = [_:null]?[*:0]const u8{ "HOME=/h", "XAUTHORITY=" };
    try testing.expectEqualStrings("", x11.AuthEnv.init(.{ .block = .{ .slice = &empty_xauthority } }).data.XAUTHORITY);
    const home_only = [_:null]?[*:0]const u8{"HOME=/h"};
    try testing.expectEqualStrings("/h", x11.AuthEnv.init(.{ .block = .{ .slice = &home_only } }).data.HOME.?);
    try testing.expectEqual(null, x11.AuthEnv.init(.{ .block = .empty }).data.HOME);
}

test "windows DisplayEnv/AuthEnv see environment changes made after init" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    @setEvalBranchQuota(10_000);
    const W = std.unicode.wtf8ToWtf16LeStringLiteral;
    const kernel32 = struct {
        extern "kernel32" fn SetEnvironmentVariableW(name: [*:0]const u16, value: ?[*:0]const u16) callconv(.winapi) std.os.windows.BOOL;
    };
    try testing.expect(kernel32.SetEnvironmentVariableW(W("DISPLAY"), W("before:0")).toBool());
    defer _ = kernel32.SetEnvironmentVariableW(W("DISPLAY"), null);
    try testing.expect(kernel32.SetEnvironmentVariableW(W("XAUTHORITY"), W("C:\\before")).toBool());
    defer _ = kernel32.SetEnvironmentVariableW(W("XAUTHORITY"), null);

    const display_env: x11.DisplayEnv = .init(.{ .block = .global });
    const auth_env: x11.AuthEnv = .init(.{ .block = .global });

    // large enough to make the process environment block move
    const big: [8000:0]u16 = @splat('a');
    try testing.expect(kernel32.SetEnvironmentVariableW(W("ZIGX_TEST_BIG"), &big).toBool());
    defer _ = kernel32.SetEnvironmentVariableW(W("ZIGX_TEST_BIG"), null);
    try testing.expect(kernel32.SetEnvironmentVariableW(W("DISPLAY"), W("after:0")).toBool());
    try testing.expect(kernel32.SetEnvironmentVariableW(W("XAUTHORITY"), W("C:\\after")).toBool());

    var display_buf: [x11.max_display_len]u8 = undefined;
    try testing.expectEqualStrings("after:0", (try x11.getDisplay(display_env, &display_buf)).string.?);
    var filename_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    try testing.expectEqualStrings("C:\\after", (try x11.getAuthFilename(auth_env, &filename_buf)).?);
}

test "getAuthFilename" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var buf: [100]u8 = undefined;
    try testing.expectEqualStrings("/x", (try x11.getAuthFilename(.{ .data = .{ .XAUTHORITY = "/x" } }, &buf)).?);
    try testing.expectEqual(null, try x11.getAuthFilename(.{ .data = .{ .HOME = null } }, &buf));
    const home_file = "/h/.Xauthority";
    try testing.expectError(error.HomeTooLong, x11.getAuthFilename(.{ .data = .{ .HOME = "/h" } }, buf[0..home_file.len]));
    try testing.expectEqualStrings(home_file, (try x11.getAuthFilename(.{ .data = .{ .HOME = "/h" } }, buf[0 .. home_file.len + 1])).?);
    try testing.expectEqual(0, buf[home_file.len]);
}

test "ChangeWindowAttributes can set an attribute to its default" {
    const window: x11.Window = .fromInt(0x1234);
    var expected: [16]u8 = undefined;
    expected[0] = @backingInt(x11.Opcode.change_window_attributes);
    expected[1] = 0;
    std.mem.writeInt(u16, expected[2..4], expected.len / 4, builtin.cpu.arch.endian());
    std.mem.writeInt(u32, expected[4..8], @backingInt(window), builtin.cpu.arch.endian());
    const mask: x11.window.OptionMask = .{ .event_mask = 1 };
    std.mem.writeInt(u32, expected[8..12], @bitCast(mask), builtin.cpu.arch.endian());
    std.mem.writeInt(u32, expected[12..16], 0, builtin.cpu.arch.endian());

    var buffer: [expected.len]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    var sink: x11.RequestSink = .{ .writer = &writer };
    try sink.ChangeWindowAttributes(window, .{ .event_mask = .{} });
    try testing.expectEqualSlices(u8, &expected, writer.buffered());

    var serialized: [x11.change_window_attributes.max_len]u8 = undefined;
    const len = x11.change_window_attributes.serialize(&serialized, window, .{ .event_mask = .{} });
    try testing.expectEqualSlices(u8, &expected, serialized[0..len]);
}

const std = @import("std");
const builtin = @import("builtin");
const testing = std.testing;
const x11 = @import("../x.zig");
