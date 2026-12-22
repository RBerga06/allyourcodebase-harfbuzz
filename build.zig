const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const linkage = b.option(std.lang.LinkMode, "linkage", "Link mode") orelse .static;

    const coretext = b.option(bool, "coretext", "Enable CoreText shaper and font backend on Apple platforms") orelse (target.result.os.tag == .macos);
    const freetype = b.option(bool, "freetype", "Build freetype") orelse true;
    const graphite = b.option(enum { false, static, dynamic }, "graphite", "Enable Graphite2 complementary shaper") orelse .false;

    const upstream = b.dependency("harfbuzz", .{});

    const lib = b.addLibrary(.{
        .name = "harfbuzz",
        .linkage = linkage,
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = true,
        }),
    });
    lib.root_module.addIncludePath(upstream.path("src"));

    var flags: std.ArrayList([]const u8) = .empty;
    defer flags.deinit(b.allocator);

    try flags.appendSlice(b.allocator, &.{
        "-DHAVE_STDBOOL_H",
    });
    if (target.result.os.tag != .windows) {
        try flags.appendSlice(b.allocator, &.{
            "-DHAVE_UNISTD_H",
            "-DHAVE_SYS_MMAN_H",
            "-DHAVE_PTHREAD=1",
        });
    }

    if (freetype) {
        if (b.systemIntegrationOption("freetype", .{})) {
            // note: the library goes under the name 'freetype2' in some
            //   configurations, e.g. Homebrew-provided freetype on macOS
            lib.root_module.linkSystemLibrary("freetype", .{});
            lib.root_module.linkSystemLibrary("freetype2", .{});
        } else if (b.lazyDependency("freetype", .{
            .target = target,
            .optimize = optimize,
            .linkage = .static,
            .png = true,
            .harfbuzz = false,
        })) |freetype_dep| {
            lib.root_module.linkLibrary(freetype_dep.artifact("freetype"));
        }
        lib.root_module.addCMacro("HAVE_FREETYPE", "1");

        // Let's just assume a new freetype
        try flags.appendSlice(b.allocator, &.{
            "-DHAVE_FT_GET_VAR_BLEND_COORDINATES=1",
            "-DHAVE_FT_SET_VAR_BLEND_COORDINATES=1",
            "-DHAVE_FT_DONE_MM_VAR=1",
            "-DHAVE_FT_GET_TRANSFORM=1",
        });
    }

    if (graphite != .false) {
        lib.root_module.addCMacro("HAVE_GRAPHITE2", "1");
        const graphite_linkage = switch (graphite) {
            .static => std.lang.LinkMode.static,
            .dynamic => std.lang.LinkMode.dynamic,
            .false => unreachable,
        };
        if (b.systemIntegrationOption("graphite2", .{})) {
            lib.root_module.linkSystemLibrary("graphite2", .{ .preferred_link_mode = graphite_linkage });
        } else {
            const graphite_dep = try b.dependencyLazy("graphite", .{
                .target = target,
                .optimize = optimize,
                .linkage = graphite_linkage,
            });
            lib.root_module.linkLibrary(graphite_dep.artifact("graphite2"));
        }
    }

    if (coretext) {
        lib.root_module.addCMacro("HAVE_CORETEXT", "1");
        lib.root_module.linkFramework("CoreText", .{});
    }

    lib.root_module.addCSourceFile(.{
        .file = upstream.path("src/harfbuzz.cc"),
        .flags = flags.items,
    });
    lib.installHeadersDirectory(
        upstream.path("src"),
        "",
        .{ .include_extensions = &.{".h"} },
    );

    b.installArtifact(lib);
}
