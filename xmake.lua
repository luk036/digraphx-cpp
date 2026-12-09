set_version("1.1.10")
set_languages("c++20")

-- Termux/Android: xmake may resolve system fmt/spdlog/abseil whose include
-- dir is $PREFIX/include. Added as `-isystem`, that dir shadows libc++'s
-- C wrappers (<string.h>, <math.h>, ...). Treat external package headers as
-- normal `-I` so the compiler keeps its own libc++ search order.
if os.getenv("PREFIX") then
    set_policy("package.include_external_headers", false)
end

set_policy("build.optimization.lto", true)

-- MSVC has no gcov runtime, so only add the coverage mode where it can work.
if is_plat("windows") then
    add_rules("mode.debug", "mode.release")
else
    add_rules("mode.debug", "mode.release", "mode.coverage")
end

-- Pin abseil to the version the CMake build uses. 20260526.0 includes
-- <bmi2intrin.h> directly when __BMI2__ is defined, which GCC 16 rejects
-- ("include <x86gprintrin.h> instead") on Ubuntu 26.04 x86-64-v3 runners.
add_requires("doctest", "fmt", "nanobench", "spdlog", "cxxopts", "abseil 20260107.1")

option("tests")
    set_default(true)
    set_showmenu(true)
    set_description("Build the doctest suite")
option_end()

option("benchmarks")
    set_default(false)
    set_showmenu(true)
    set_description("Build the nanobench micro-benchmarks")
option_end()

option("standalone")
    set_default(true)
    set_showmenu(true)
    set_description("Build the standalone example")
option_end()

-- Coverage is gcov-based (GCC/Clang). MSVC has no gcov runtime, so warn instead
-- of silently pretending the build is instrumented.
if is_mode("coverage") and is_plat("windows") then
    print("warning: coverage mode requires GCC/Clang (gcov); MSVC builds will not be instrumented")
end

add_includedirs("include", "../py2cpp/include", "../mywheel-cpp/include")

if is_mode("release") then
    set_optimize("fastest")
end

if is_plat("linux") then
    set_warnings("all", "error")
    -- Termux/Android ships its libc++ headers under $PREFIX
    local prefix = os.getenv("PREFIX")
    if prefix then
        add_cxflags("-Wno-unused-command-line-argument", {force = true})
        add_sysincludedirs(prefix .. "/include/c++/v1", {public = true})
    end
elseif is_plat("windows") then
    add_cxflags("/EHsc /utf-8 /W4 /WX /wd4702", {force = true})
end

-- Link abseil by absolute path. A system abseil (e.g. Termux's `abseil-cpp`
-- .so in $PREFIX/lib) can otherwise be picked up before the version xmake
-- installed, mixing library and header versions at link time.
target("DiGraphX")
    set_kind("static")
    add_files("source/*.cpp")
    add_packages("fmt", "spdlog")
    add_packages("abseil", {linkpath = true})
    add_headerfiles("include/(digraphx/**.hpp)")
    add_includedirs("include", {public = true})
    add_rules("utils.install.cmake_importfiles")

if has_config("tests") then
    target("test_digraphx")
        add_deps("DiGraphX")
        add_files("test/source/*.cpp")
        add_packages("doctest", "fmt", "spdlog")
        add_packages("abseil", {linkpath = true})
        add_tests("default")

        -- rapidcheck is optionally provided by a CMake build
        local rapidcheck_dir = path.join(os.projectdir(), "build", "_deps", "rapidcheck-src")
        local rapidcheck_lib_dir = path.join(os.projectdir(), "build", "_deps", "rapidcheck-build")
        local rapidcheck_lib = nil

        if is_plat("windows") then
            rapidcheck_lib_dir = path.join(rapidcheck_lib_dir, "Release")
            rapidcheck_lib = path.join(rapidcheck_lib_dir, "rapidcheck.lib")
        else
            rapidcheck_lib = path.join(rapidcheck_lib_dir, "librapidcheck.a")
        end

        if os.isdir(rapidcheck_dir) and os.isfile(rapidcheck_lib) then
            add_includedirs(path.join(rapidcheck_dir, "include"))
            add_linkdirs(rapidcheck_lib_dir)
            add_links("rapidcheck")
            add_defines("RAPIDCHECK_H")
        end
end

if has_config("standalone") then
    target("standalone")
        add_deps("DiGraphX")
        add_files("standalone/source/*.cpp")
        add_packages("fmt", "spdlog", "cxxopts")
        add_packages("abseil", {linkpath = true})
end

-- one target per bench/BM_*.cpp, matching the CMake glob
if has_config("benchmarks") then
    for _, bench_file in ipairs(os.files("bench/*.cpp")) do
        local bench_name = path.basename(bench_file)
        target(bench_name)
            set_kind("binary")
            add_deps("DiGraphX")
            add_files(bench_file)
            add_packages("fmt", "nanobench")
            add_packages("abseil", {linkpath = true})
    end
end
