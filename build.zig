//! Build script for studiola-zig.
//!
//! Structured like wrinkles' build.zig: a shared `Options` struct carrying the
//! common steps, small helpers that each build one kind of artifact (module
//! with tests/docs/check, C++ shim, ABI conformance test), a `build_options`
//! module that records the git revision, and a short `build()` that composes
//! them.
//!
//! Steps:
//!   test                  all unit and ABI conformance tests
//!   test-<module>         one module's tests
//!   docs, docs-<module>   documentation
//!   check                 everything compiles (for zls)

const std = @import("std");

/// C++ compilation arguments for the MeshulaLab shim.
const CXX_ARGS = [_][]const u8{
    "-std=c++20",
    "-fno-sanitize=undefined",
    "-Wall",
    "-Wextra",
};

/// build options for the studiola-zig project
pub const Options = struct {
    optimize: std.builtin.OptimizeMode,
    target: std.Build.ResolvedTarget,

    /// select which tests to run
    test_filter: ?[]const u8 = null,

    // common build steps to attach artifacts to

    /// unit test step
    test_step: *std.Build.Step,
    /// documentation generation step
    all_docs_step: *std.Build.Step,
    /// code check step (for zls)
    all_check_step: *std.Build.Step,
};

/// Returns the result of running `git rev-parse HEAD`, read from `.git`.
pub fn rev_HEAD(
    allocator: std.mem.Allocator,
    io: std.Io,
) ![]const u8
{
    const max = 1024;
    const dirg = try std.Io.Dir.cwd().openDir(io, ".git", .{});

    const head_file = std.mem.trim(
        u8,
        try dirg.readFileAlloc(
            io,
            "HEAD",
            allocator,
            .limited(max),
        ),
        "\n",
    );

    // a detached HEAD holds the hash itself, otherwise "ref: refs/heads/x"
    if (std.mem.startsWith(u8, head_file, "ref: ") == false)
    {
        return head_file;
    }

    return std.mem.trim(
        u8,
        try dirg.readFileAlloc(
            io,
            head_file[5..],
            allocator,
            .limited(max),
        ),
        "\n",
    );
}

/// options for module_with_tests_and_artifact
pub const CreateModuleOptions = struct {
    b: *std.Build,
    options: Options,
    /// file path to root source file
    fpath: []const u8,
    deps: []const std.Build.Module.Import = &.{},
};

/// build a module w/ unit tests, docs, and the check step (for zls)
pub fn module_with_tests_and_artifact(
    comptime name: []const u8,
    opts: CreateModuleOptions,
) *std.Build.Module
{
    const mod = opts.b.addModule(
        name,
        .{
            .root_source_file = opts.b.path(opts.fpath),
            .imports = opts.deps,
            .optimize = opts.options.optimize,
            .target = opts.options.target,
        },
    );

    // unit tests for the module
    const mod_unit_tests = unit_tests: {
        const mod_unit_tests = opts.b.addTest(
            .{
                .name = "test-" ++ name,
                .root_module = mod,
                .filters = &.{
                    opts.options.test_filter orelse &.{},
                },
            },
        );

        // test runner step
        const run_unit_tests = opts.b.addRunArtifact(mod_unit_tests);

        const mod_test_step = opts.b.step(
            "test-" ++ name,
            "Run unit tests for " ++ name,
        );
        mod_test_step.dependOn(&run_unit_tests.step);
        opts.options.test_step.dependOn(mod_test_step);

        break :unit_tests mod_unit_tests;
    };

    // docs
    {
        const install_docs = opts.b.addInstallDirectory(
            .{
                .source_dir = mod_unit_tests.getEmittedDocs(),
                .install_dir = .prefix,
                .install_subdir = "docs/" ++ name,
            },
        );

        // each module gets an individual docs step
        const docs_step = opts.b.step(
            "docs-" ++ name,
            "Copy documentation artifacts to prefix path",
        );
        docs_step.dependOn(&install_docs.step);
        opts.options.all_docs_step.dependOn(docs_step);
    }

    // zls checks
    {
        opts.options.all_check_step.dependOn(&mod_unit_tests.step);
    }

    return mod;
}

/// The C++ shim that registers Zig activities as real MeshulaLab::Activity
/// objects (see src/shim/zig_activity.cpp). A static library: its MeshulaLab
/// symbols resolve when the host links LabRavenCore. Also part of `check` and
/// `test`, so it must at least compile.
pub fn cpp_shim_library(
    b: *std.Build,
    options: Options,
    meshulalab: *std.Build.Dependency,
) *std.Build.Step.Compile
{
    const labcmd2 = meshulalab.builder.dependency("LabCmd2", .{});

    const shim_mod = b.createModule(
        .{
            .target = options.target,
            .optimize = options.optimize,
            .link_libc = true,
            .link_libcpp = true,
        },
    );
    shim_mod.addCSourceFiles(
        .{
            .files = &.{"src/shim/zig_activity.cpp"},
            .flags = &CXX_ARGS,
        },
    );
    shim_mod.addIncludePath(meshulalab.path("src/Core"));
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

    options.test_step.dependOn(&shim.step);
    options.all_check_step.dependOn(&shim.step);

    return shim;
}

/// ABI conformance: the real MeshulaLab headers, translated by translate-c,
/// compared with `src/abi.zig` (see test/abi_conformance.zig).
pub fn abi_conformance_test(
    b: *std.Build,
    options: Options,
    meshulalab: *std.Build.Dependency,
) void
{
    const translate_c = b.addTranslateC(
        .{
            .root_source_file = b.path("test/c_abi.h"),
            .target = options.target,
            .optimize = options.optimize,
            .link_libc = true,
        },
    );
    translate_c.addIncludePath(meshulalab.path("src/Core"));

    const abi_mod = b.createModule(
        .{
            .root_source_file = b.path("src/abi.zig"),
            .target = options.target,
            .optimize = options.optimize,
        },
    );

    const conformance = b.addTest(
        .{
            .name = "test-abi-conformance",
            .root_module = b.createModule(
                .{
                    .root_source_file = b.path("test/abi_conformance.zig"),
                    .target = options.target,
                    .optimize = options.optimize,
                    .imports = &.{
                        .{ .name = "abi", .module = abi_mod },
                        .{
                            .name = "c_abi",
                            .module = translate_c.createModule(),
                        },
                    },
                },
            ),
            .filters = &.{
                options.test_filter orelse &.{},
            },
        },
    );

    const step = b.step(
        "test-abi-conformance",
        "Compare src/abi.zig with the MeshulaLab C headers",
    );
    step.dependOn(&b.addRunArtifact(conformance).step);
    options.test_step.dependOn(step);
    options.all_check_step.dependOn(&conformance.step);
}

/// Runs a Zig `Activity(T)` through a live MeshulaLab orchestrator (create,
/// register via the shim, activate, service, UI pass). Needs LabRavenCore and
/// the shim linked, so it is its own step, part of `test`.
pub fn orchestrator_smoke_test(
    b: *std.Build,
    options: Options,
    meshulalab: *std.Build.Dependency,
    studiola: *std.Build.Module,
    shim: *std.Build.Step.Compile,
) void
{
    const test_mod = b.createModule(
        .{
            .root_source_file = b.path("test/orchestrator_smoke.zig"),
            .target = options.target,
            .optimize = options.optimize,
            .link_libc = true,
            .link_libcpp = true,
            .imports = &.{
                .{ .name = "studiola", .module = studiola },
            },
        },
    );
    test_mod.linkLibrary(shim);
    test_mod.linkLibrary(meshulalab.artifact("LabRavenCore"));

    const smoke = b.addTest(
        .{
            .name = "test-orchestrator-smoke",
            .root_module = test_mod,
            .filters = &.{
                options.test_filter orelse &.{},
            },
        },
    );

    const step = b.step(
        "test-orchestrator-smoke",
        "Run a Zig activity through a live MeshulaLab orchestrator",
    );
    step.dependOn(&b.addRunArtifact(smoke).step);
    options.test_step.dependOn(step);
    options.all_check_step.dependOn(&smoke.step);
}

/// Installs the shared libraries a Studiola executable loads (LabRavenCore
/// and
/// LabGL's labgl, rgfw, imgui, implot and zlgl dylibs) into <prefix>/lib and
/// gives `exe` an rpath to them, so it runs from <prefix>/bin from any
/// directory.
pub fn install_runtime_libraries(
    b: *std.Build,
    exe: *std.Build.Step.Compile,
    meshulalab: *std.Build.Dependency,
    labgl: *std.Build.Dependency,
) void
{
    b.installArtifact(meshulalab.artifact("LabRavenCore"));
    for (
        [_][]const u8{
            "labgl",
            "labgl_rgfw",
            "labgl_imgui",
            "labgl_implot",
            "zlgl",
        },
    ) |name|
    {
        b.installArtifact(labgl.artifact(name));
    }
    if (exe.rootModuleTarget().os.tag.isDarwin())
    {
        b.installArtifact(labgl.artifact("labgl_metal_window"));
    }
    exe.root_module.addRPathSpecial(
        if (exe.rootModuleTarget().os.tag.isDarwin()) (
            "@executable_path/../lib"
        )
        else "$ORIGIN/../lib",
    );
}

/// An executable that uses the `studiola` module, with install and run steps
/// (`run-<name>`; arguments after `--` are passed through).
pub fn example_executable(
    b: *std.Build,
    comptime name: []const u8,
    comptime description: []const u8,
    comptime main_file_name: []const u8,
    options: Options,
    studiola: *std.Build.Module,
    meshulalab: *std.Build.Dependency,
    labgl: *std.Build.Dependency,
) *std.Build.Step.Compile
{
    const exe = b.addExecutable(
        .{
            .name = name,
            .root_module = b.createModule(
                .{
                    .root_source_file = b.path(main_file_name),
                    .target = options.target,
                    .optimize = options.optimize,
                    .imports = &.{
                        .{ .name = "studiola", .module = studiola },
                    },
                },
            ),
        },
    );

    install_runtime_libraries(b, exe, meshulalab, labgl);

    const install_exe_step = b.addInstallArtifact(exe, .{});
    const install_step = b.step(
        "install-" ++ name,
        "Install " ++ name ++ ": " ++ description,
    );
    install_step.dependOn(&install_exe_step.step);
    b.getInstallStep().dependOn(install_step);

    const run_step = b.step(
        "run-" ++ name,
        "Run " ++ name ++ ": " ++ description,
    );
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.addPassthruArgs();
    run_step.dependOn(&run_cmd.step);

    options.all_check_step.dependOn(&exe.step);

    return exe;
}

/// A plugin: a shared library that exports `LabGetPluginDescriptor` (see
/// src/plugin.zig), installed to <prefix>/plugins, where a host run from
/// <prefix>/bin finds it. Its rpath reaches the shared libraries in
/// <prefix>/lib, so it shares the host's one ImGui context. Returns the
/// library.
pub fn add_plugin(
    b: *std.Build,
    comptime name: []const u8,
    comptime description: []const u8,
    comptime main_file_name: []const u8,
    options: Options,
    studiola: *std.Build.Module,
) *std.Build.Step.Compile
{
    const lib = b.addLibrary(
        .{
            .name = name,
            .linkage = .dynamic,
            .root_module = b.createModule(
                .{
                    .root_source_file = b.path(main_file_name),
                    .target = options.target,
                    .optimize = options.optimize,
                    .link_libc = true,
                    .imports = &.{
                        .{ .name = "studiola", .module = studiola },
                    },
                },
            ),
        },
    );
    lib.root_module.addRPathSpecial(
        if (lib.rootModuleTarget().os.tag.isDarwin()) (
            "@loader_path/../lib"
        )
        else "$ORIGIN/../lib",
    );

    const install_lib = b.addInstallArtifact(
        lib,
        .{ .dest_dir = .{ .override = .{ .custom = "plugins" } } },
    );
    const install_step = b.step(
        "install-" ++ name,
        "Install plugin " ++ name ++ ": " ++ description,
    );
    install_step.dependOn(&install_lib.step);
    b.getInstallStep().dependOn(install_step);

    options.all_check_step.dependOn(&lib.step);

    return lib;
}

/// `smoke-hello`: stages the hello host, its plugin and its shared libraries
/// in the layout `install` produces (bin, plugins, lib), runs the host for a
/// few frames and checks it loaded the plugin's activity. Staged inside the
/// build cache, so it does not depend on the install prefix. Not part of
/// `test`: it needs a display.
pub fn smoke_hello_step(
    b: *std.Build,
    host: *std.Build.Step.Compile,
    plugin: *std.Build.Step.Compile,
    meshulalab: *std.Build.Dependency,
    labgl: *std.Build.Dependency,
) void
{
    const stage = b.addWriteFiles();
    const host_path = stage.addCopyFile(
        host.getEmittedBin(),
        b.pathJoin(&.{ "bin", host.out_filename }),
    );
    _ = stage.addCopyFile(
        plugin.getEmittedBin(),
        b.pathJoin(&.{ "plugins", plugin.out_filename }),
    );

    var libs: std.ArrayList(*std.Build.Step.Compile) = .empty;
    libs.append(b.allocator, meshulalab.artifact("LabRavenCore")) catch @panic("OOM");
    for (
        [_][]const u8{
            "labgl",
            "labgl_rgfw",
            "labgl_imgui",
            "labgl_implot",
            "zlgl",
        },
    ) |name|
    {
        libs.append(b.allocator, labgl.artifact(name)) catch @panic("OOM");
    }
    if (host.rootModuleTarget().os.tag.isDarwin())
    {
        libs.append(
            b.allocator,
            labgl.artifact("labgl_metal_window"),
        ) catch @panic("OOM");
    }
    for (libs.items)
        |lib|
    {
        _ = stage.addCopyFile(
            lib.getEmittedBin(),
            b.pathJoin(&.{ "lib", lib.out_filename }),
        );
    }

    const run = std.Build.Step.Run.create(b, "smoke-hello");
    run.addFileArg(host_path);
    run.addArgs(&.{ "--frames", "30" });
    run.expectExitCode(0);
    run.expectStdOutMatch("Registered activity - Hello Plugin");
    b.step(
        "smoke-hello",
        "Run the hello host and plugin for 30 frames (needs a display)",
    ).dependOn(&run.step);
}

pub fn build(
    b: *std.Build,
) !void
{
    //
    // Options and system checks
    //
    const options = Options{
        .optimize = b.standardOptimizeOption(.{}),
        .target = b.standardTargetOptions(.{}),
        .test_filter = b.option(
            []const u8,
            "test-filter",
            "filter for tests to run",
        ) orelse null,
        // steps
        .test_step = b.step(
            "test",
            "step to run all unit tests",
        ),
        .all_docs_step = b.step(
            "docs",
            "build the documentation for the entire library",
        ),
        .all_check_step = b.step(
            "check",
            "Check if everything compiles",
        ),
    };

    const build_options = b.addOptions();
    {
        // the git revision this build was made from
        build_options.addOption(
            []const u8,
            "hash",
            (rev_HEAD(b.allocator, b.graph.io) catch "COULDNT READ HASH"),
        );
    }

    // createModule turns the options into a module that can be imported.
    const build_options_mod = build_options.createModule();

    //
    // dependencies
    //
    const meshulalab = b.dependency(
        "MeshulaLab",
        .{ .target = options.target, .optimize = options.optimize },
    );

    // LabGL, built dynamically with the same arguments as MeshulaLab's own
    // dependency on it, so both resolve to ONE build: one shared imgui.
    const labgl = b.dependency(
        "LabGL",
        .{
            .target = options.target,
            .optimize = options.optimize,
            .linkage = std.builtin.LinkMode.dynamic,
        },
    );

    //
    // modules and artifacts
    //
    const shim = cpp_shim_library(b, options, meshulalab);

    const studiola = module_with_tests_and_artifact(
        "studiola",
        .{
            .b = b,
            .options = options,
            .fpath = "src/root.zig",
            .deps = &.{
                .{ .name = "build_options", .module = build_options_mod },
                .{ .name = "zlgl", .module = labgl.module("zlgl") },
            },
        },
    );
    studiola.linkLibrary(shim);
    studiola.linkLibrary(meshulalab.artifact("LabRavenCore"));

    abi_conformance_test(b, options, meshulalab);

    orchestrator_smoke_test(b, options, meshulalab, studiola, shim);

    const hello = example_executable(
        b,
        "hello",
        "A hard-coded test activity in the Studiola host",
        "examples/hello.zig",
        options,
        studiola,
        meshulalab,
        labgl,
    );

    const hello_plugin = add_plugin(
        b,
        "hello-plugin",
        "A Zig plugin with one activity",
        "examples/hello_plugin.zig",
        options,
        studiola,
    );

    smoke_hello_step(b, hello, hello_plugin, meshulalab, labgl);
}
