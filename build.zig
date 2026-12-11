const builtin = @import("builtin");
const std = @import("std");

/// Create the xtt (x11 true type) module with a custom TrueType module.
pub fn createXtt(b: *std.Build, zigx_dep: *std.Build.Dependency, TrueType: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = zigx_dep.path("xtt/xtt.zig"),
        .imports = &.{
            .{ .name = "x11", .module = zigx_dep.module("x11") },
            .{ .name = "TrueType", .module = TrueType },
        },
    });
}

const Example = struct {
    name: []const u8,
    needs_text: bool = false,
    /// Waits for a person, so only `zig build test` runs it, not
    /// test-non-interactive.
    interactive: bool = true,
    linux_only: bool = false,
};

const examples = [_]Example{
    // ordered by what's easier to test first
    .{ .name = "getserverfontnames", .interactive = false },
    .{ .name = "queryfont", .interactive = false },
    .{ .name = "dri3", .interactive = false },
    .{ .name = "hello" },
    .{ .name = "graphics" },
    .{ .name = "fontviewer" },
    .{ .name = "present" },
    .{ .name = "syncobj", .interactive = false, .linux_only = true },
    .{ .name = "keys" },
    .{ .name = "input" },
    .{ .name = "draw" },
    .{ .name = "transparent" },
    .{ .name = "testexample" },
    .{ .name = "text", .needs_text = true },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // staticio keeps our executables small, see https://github.com/marler8997/zig-staticio
    const patched_std = b.dependency("patch", .{
        .std_patches = &[_]std.Build.LazyPath{
            b.dependency("staticio", .{}).namedLazyPath("std.patch"),
        },
    }).module("std");

    // In almost all cases, Zig programs should only use this module, not the
    // library defined below, that's for C programs.
    const x_mod = b.addModule("x11", .{
        .root_source_file = b.path("src/x.zig"),
    });

    const true_type_mod = b.dependency("TrueType", .{}).module("TrueType");
    const xtt_mod = b.addModule("xtt", .{
        .root_source_file = b.path("xtt/xtt.zig"),
        .imports = &.{
            .{ .name = "x11", .module = x_mod },
            .{ .name = "TrueType", .module = true_type_mod },
        },
    });

    const examples_exe = b.addExecutable(.{
        .name = "examples",
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/runall.zig"),
            .target = target,
            .optimize = .debug,
            .single_threaded = true,
            .imports = &.{.{ .name = "std", .module = patched_std }},
        }),
    });
    const run_examples = b.addRunArtifact(examples_exe);
    const run_non_interactive_examples = b.addRunArtifact(examples_exe);

    const test_step = b.step("test", "Run all tests and interactive examples)");
    test_step.dependOn(&run_examples.step);
    const test_unit = b.step("test-unit", "Run unit tests, which need no X server");
    const test_non_interactive = b.step(
        "test-non-interactive",
        "Run unit tests and the examples that need an X server but no person",
    );
    test_non_interactive.dependOn(test_unit);
    test_non_interactive.dependOn(&run_non_interactive_examples.step);
    test_step.dependOn(test_non_interactive);

    const build_examples_step = b.step("build-examples", "");

    const check = b.step("check", "Check if all examples compile");
    for (examples) |example| {
        if (example.linux_only and target.result.os.tag != .linux) continue;
        const example_mod = b.createModule(.{
            .root_source_file = b.path(b.fmt("examples/{s}.zig", .{example.name})),
            .optimize = optimize,
            .target = target,
            .single_threaded = true,
            .imports = &.{
                .{ .name = "std", .module = patched_std },
                .{ .name = "x11", .module = x_mod },
            },
        });
        if (example.needs_text) {
            example_mod.addImport("xtt", xtt_mod);

            const inter = b.dependency("inter", .{});
            example_mod.addImport("InterVariable.ttf", b.createModule(.{
                .root_source_file = inter.path("InterVariable.ttf"),
            }));
        }

        const exe = b.addExecutable(.{
            .name = example.name,
            .root_module = example_mod,
        });

        const exe_check = b.addExecutable(.{
            .name = b.fmt("{s}_check", .{example.name}),
            .root_module = example_mod,
        });
        check.dependOn(&exe_check.step);

        const install = b.addInstallArtifact(exe, .{});
        build_examples_step.dependOn(&install.step);
        b.getInstallStep().dependOn(&install.step);
        b.step(b.fmt("build-{s}", .{example.name}), "").dependOn(&install.step);

        const run_all = if (example.interactive) run_examples else run_non_interactive_examples;
        run_all.addArtifactArg(exe);
        run_all.step.dependOn(&install.step);

        const run = b.addRunArtifact(exe);
        run.step.dependOn(&install.step);
        run.addPassthruArgs();
        b.step(example.name, "").dependOn(&run.step);
    }

    // This library is for C programs, not Zig programs
    const x11_lib = b.addLibrary(.{
        .name = "x11",
        .root_module = b.createModule(.{
            .root_source_file = b.path("c/x11.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    x11_lib.root_module.addImport("x11", x_mod);
    x11_lib.root_module.addIncludePath(b.path("c/include"));
    x11_lib.installHeadersDirectory(
        b.path("c/include/X11"),
        "X11",
        .{},
    );
    x11_lib.root_module.link_libc = true;
    {
        const install = b.addInstallArtifact(x11_lib, .{});
        b.step("lib", "").dependOn(&install.step);
        // disabled for now as the build is currently broken
        // b.getInstallStep().dependOn(&install.step);
    }

    {
        const exe = b.addExecutable(.{
            .name = "hellox11",
            .root_module = b.createModule(.{
                .target = target,
                .optimize = optimize,
            }),
        });
        exe.root_module.addCSourceFiles(.{
            .files = &.{"c/example/hellox11.c"},
        });
        exe.root_module.addIncludePath(b.path("include"));
        exe.root_module.link_libc = true;
        exe.root_module.linkLibrary(x11_lib);

        const install = b.addInstallArtifact(exe, .{});
        b.step("install-hellox11b", "").dependOn(&install.step);
        // disabled for now as the build is currently broken
        // b.getInstallStep().dependOn(&install.step);

        // run_examples.addArtifactArg(exe);
        // run_examples.step.dependOn(&install.step);

        const run = b.addRunArtifact(exe);
        run.step.dependOn(&install.step);
        run.addPassthruArgs();
        b.step("hellox11", "").dependOn(&run.step);
    }

    {
        const x_mod_with_target = b.createModule(.{
            .root_source_file = b.path("src/x.zig"),
            .target = target,
        });
        const unit_tests = b.addTest(.{
            .root_module = x_mod_with_target,
        });
        const run = b.addRunArtifact(unit_tests);
        test_unit.dependOn(&run.step);
    }

    {
        const xauth_exe = b.addExecutable(.{
            .name = "xauth",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/xauth.zig"),
                .target = target,
                .optimize = optimize,
                .single_threaded = true,
                .imports = &.{
                    .{ .name = "std", .module = patched_std },
                    .{ .name = "x11", .module = x_mod },
                },
            }),
        });
        const install = b.addInstallArtifact(xauth_exe, .{});
        b.step("install-xauth", "").dependOn(&install.step);
        test_unit.dependOn(&install.step);

        const run = b.addRunArtifact(xauth_exe);
        run.step.dependOn(&install.step);
        run.addPassthruArgs();
        b.step("xauth", "Run the xauth cmdline tool").dependOn(&run.step);
    }
}
