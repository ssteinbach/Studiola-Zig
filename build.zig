//! studiola-zig build.
//!
//! Phase 3: the `studiola` module (ABI layer) and `zig build test`, which
//! checks the ABI mirrors against MeshulaLab's C headers.

const std = @import("std");

pub fn build(
    b: *std.Build,
) void
{
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const meshulalab = b.dependency("MeshulaLab", .{});
    const core_headers = meshulalab.path("src/Core");

    const studiola = b.addModule(
        "studiola",
        .{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        },
    );

    // C++ shim that registers Zig activities as real MeshulaLab::Activity
    // objects (see src/shim/zig_activity.cpp). A static library: its
    // MeshulaLab symbols resolve when the host links LabRavenCore.
    const labcmd2 = meshulalab.builder.dependency("LabCmd2", .{});
    const shim_mod = b.createModule(
        .{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = true,
        },
    );
    shim_mod.addCSourceFiles(
        .{
            .files = &.{"src/shim/zig_activity.cpp"},
            .flags = &.{ "-std=c++20", "-fno-sanitize=undefined", "-Wall", "-Wextra" },
        },
    );
    shim_mod.addIncludePath(core_headers);
    shim_mod.addIncludePath(meshulalab.path("src"));
    shim_mod.addIncludePath(labcmd2.path("include"));
    const shim = b.addLibrary(
        .{
            .name = "studiola_shim",
            .linkage = .static,
            .root_module = shim_mod,
        },
    );
    b.installArtifact(shim);

    // ABI conformance: the real headers, translated by translate-c.
    const translate_c = b.addTranslateC(
        .{
            .root_source_file = b.path("test/c_abi.h"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        },
    );
    translate_c.addIncludePath(core_headers);

    const abi_mod = b.createModule(
        .{
            .root_source_file = b.path("src/abi.zig"),
            .target = target,
            .optimize = optimize,
        },
    );
    const conformance = b.addTest(
        .{
            .root_module = b.createModule(
                .{
                    .root_source_file = b.path("test/abi_conformance.zig"),
                    .target = target,
                    .optimize = optimize,
                    .imports = &.{
                        .{ .name = "abi", .module = abi_mod },
                        .{ .name = "c_abi", .module = translate_c.createModule() },
                    },
                },
            ),
        },
    );
    const unit = b.addTest(.{ .root_module = studiola });

    const test_step = b.step("test", "Run unit and ABI conformance tests");
    test_step.dependOn(&shim.step); // the shim must at least compile
    test_step.dependOn(&b.addRunArtifact(conformance).step);
    test_step.dependOn(&b.addRunArtifact(unit).step);
}
