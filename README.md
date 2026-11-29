# BUILDER

Build-time deploy and packaging for the Skyrim projects. A build only ever writes into its build folder: every product
(an SKSE mod or a desktop app) is staged there as `stage/<config>/<Name>`, laid out exactly as it ships. Deploy then
mirrors that tree into the MO2 mods folder or the tools folder, and `package` zips the same tree for release.

## Opting in

```cmake
include(FetchContent)
FetchContent_Declare(BUILDER
    GIT_REPOSITORY https://github.com/Cassieandstuff/libs-BUILDER.git
    GIT_TAG        <full 40-character commit SHA>)
FetchContent_MakeAvailable(BUILDER)
```

That's all: the `builder_*` functions are global from here on. Pin a full SHA, never a branch. To work on BUILDER
and a consumer together, point the consumer at your checkout in its `CMakeUserPresets.json`:
`"FETCHCONTENT_SOURCE_DIR_BUILDER": "D:/Projects/Common/internal/BUILDER"`.

When a project fetches another project that also uses BUILDER, the first declaration wins: the outer project's pin
governs both.

## Functions

```cmake
builder_stage_plugin(<target> MOD "<Mod Name>")
builder_stage_files(MOD "<Mod Name>" DIR <source dir> [TO <subpath>] [OWNED])
builder_stage_generated(MOD|APP "<Name>" DIR <build dir> DEPENDS <target>... [TO <subpath>] [OWNED])
builder_stage_app(<target> APP "<App Name>" [LOADED <pattern>...] [FILES <dir> AS <name>]...)
builder_package(MOD|APP "<Name>" [VERSION <v>])
builder_stage_swf(MOD|APP "<Name>" SRC <source dir> TO <path in the product>.swf)
builder_swf(<target> SRC <source dir> OUT <file>.swf)
builder_asset(<name> COMMAND <arg>... OUTPUTS <path in entry> TO <build path>...
              [GENERATOR <target>...] [INPUTS <path>...] [CODE <path>...] [OPTIONS <string>...] [HISTORY <dir>])
```

| Function | Stages into `stage/<config>/<Name>` |
|---|---|
| `builder_stage_plugin` | the plugin DLL and its `.pdb` → `SKSE/Plugins/` |
| `builder_stage_files` | a source tree (`Data/<x>`, a schema folder, …) → the product root or `TO` |
| `builder_stage_generated` | a tree the build makes (packed bundles, compiled menus, a stamped schema), verbatim; `DEPENDS` builds it first |
| `builder_stage_app` | the exe, its `.pdb`, every DLL it loads, Qt's plugins (via `windeployqt` when the target links Qt 6), the DLLs it loads by name at run time (`LOADED`: file patterns in the exe's build folder, e.g. a render backend), and each `FILES` folder as `<name>` |
| `builder_package` | adds a zip of the stage to the `package` target (`builder-package` when a dependency enabled CPack, which reserves `package`) |
| `builder_stage_swf` | a Scaleform movie compiled from its source folder at build time → `TO` (e.g. `Interface/My Mod/menu.swf`) |
| `builder_swf` | only compiles: a target `<target>` that writes `OUT`, for a consumer that stages it itself |
| `builder_asset` | only generates: a target `builder-asset-<name>` that makes the asset once per content key, shared by every build tree (below) |

### Scaleform movies (.swf)

A movie's source of record is a folder; the `.swf` is a build artifact and never committed. JPEXS FFDec compiles it:

- `base.xml`: FFDec's SWF XML (`ffdec -swf2xml` of any movie shows the format): the stage, symbols, `ExportAssetsTag`
  linkage names, and placeholder action tags (`DoActionTag`/`DoInitActionTag` with `actionBytes="00"`).
- `scripts/` (optional): AS2 laid out as `ffdec -export script` writes it, compiled over the placeholders:
  `frame_1/DoAction.as` for the movie's frame, `<export name>.as` for a symbol's `DoInitAction`, and
  `__Packages/<package>/<Class>.as` for an AS2 class (an empty sprite exported as `__Packages.<package>.<Class>`
  with its own `DoInitAction`).
- `images/*.png` (optional): each is embedded and exported under its file name, before the movie's last `ShowFrame`.

It needs `java` (JRE 11+; `JAVA_HOME`, the PATH, or `BUILDER_JAVA`) and FFDec's `ffdec.jar`: `BUILDER_FFDEC_JAR`
(cache or environment variable) names a local one, used as is; otherwise configure downloads the pinned FFDec release
into `BUILDER_TOOLS_CACHE` (environment; the build folder when unset) and checks its jar's SHA256. A missing tool or a
script that does not compile fails the build: a stale movie is never shipped.

### Shared generated assets (`builder_asset`)

An asset that is slow to make and the same for every build tree on the same code (a base bundle regenerated from the
game's archives, say) is made once and shared. `COMMAND` writes into `@ENTRY@`, a fresh folder; each `OUTPUTS` file
it makes there is hard-linked to its build path (a copy across volumes). The entry lives at `<cache>/<name>/<key>`,
where `<cache>` is `BUILDER_ASSET_CACHE` (environment), or `_builder-assets` in the build folder when unset.

The key hashes everything that can shape the output, and a missing piece would ship a stale asset without a word, so
it errs toward regenerating:

- the content of every file the compiler read for the `GENERATOR` targets and every target they link (MSVC's
  `/sourceDependencies` reports, which BUILDER turns on for those targets; a work tree's whole content where there is
  no report), their sources, their flags and usage requirements, the imported libraries they link, and the toolchain;
- the command line, the configuration and `OPTIONS`;
- the content of every file under `INPUTS` (data the generator reads), named relative to its `INPUTS` path, so the
  same data moved to another folder keeps its key, and `CODE` (anything else it reads: scripts, templates).

Paths in the key are relative to their root (the build folder, a work tree), so two worktrees of the same commit
share an entry and a topic that changes the generator gets its own. Each entry's `key.txt` lists what went in: diff
two to see why a regeneration happened. File hashes are remembered by path, size and modification time, so an
unchanged input is not read again.

Entries are immutable and read-only; a failed generation caches nothing and leaves no stale output behind.
`HISTORY <dir>` keeps `<dir>/current` and `<dir>/previous` as junctions to this build's entry and the one before it,
for diffing two generations without a copy (a real folder already there is moved to `<name>.pre-cache`). Each entry's
`refs/` names the build trees that use it, for a collector to keep: BUILDER itself never deletes an entry.

Rules every stage follows:

- **`_` means "not shipped" in authored trees** (`builder_stage_files`, app `FILES`): any path with a `_`-prefixed
  folder or file, at any depth, is left out. Generated trees are staged verbatim.
- **Never written in place**: a changed file is removed and then copied, so a hard link into a shared asset entry is
  never written through. A read-only source (an asset entry's file) is hard-linked into the stage; deploy and package
  always copy, and the copies are writable.
- **Merge by default**: deploy copies a file only when its contents differ and never deletes what it didn't stage
  (a regenerated bundle beside yours survives). `OWNED` marks a subfolder BUILDER controls completely: it is cleared
  in the stage and at the destination before copying. `FILES` folders of an app are always owned.
- **Symbols travel with their binary**: a `.pdb` is staged and deployed with its DLL/exe; when a build makes none,
  the old one is removed instead of left beside a new binary.
- **App folders hold no stale DLLs**: DLLs at the top of an app folder that the current build didn't stage are removed
  (a Debug/Release switch can't mix runtimes).
- **Debugging runs the stage**: an app's Visual Studio debugger command is set to the staged exe, unless the project
  set its own `VS_DEBUGGER_COMMAND`.

Call every function for one product in the directory that creates its target: CMake only accepts post-build commands
there, and BUILDER wires them at the end of that directory.

**Limitation**: staging and deploy run after the product's target builds. Editing only data files (no code change)
doesn't rebuild the target, so it doesn't redeploy; rebuild the target to push data-only edits.

## Environment variables

Read at configure time (re-run configure after changing one). These are the only place destinations come from.

| Variable | Used for | Unset | Set to a missing folder |
|---|---|---|---|
| `SKYRIM_MODS_FOLDER` | MO2's `mods` folder: mod `<Name>` deploys to `<root>/<Name>/` | mods aren't deployed | configure fails |
| `SKYRIM_TOOLS_FOLDER` | the tools folder: app `<Name>` deploys to `<root>/<Name>/` | apps aren't deployed | configure fails |
| `BUILDER_ASSET_CACHE` | where `builder_asset` entries live, shared by every build tree that sets it | `_builder-assets` in the build folder | created |
| `SKYRIM_PACKAGE_FOLDER` | release zips, as `<root>/<project>/<git branch>/<Name>[ <version>].zip` | zips go to `build/…/package/<config>/` | configure fails |

Configure prints where each product goes. `-DBUILDER_DEPLOY=OFF` turns deploying off for one build tree without
touching the environment.

## Building and packaging

```bash
cmake --build <build dir> --config RelWithDebInfo                    # builds, stages, deploys
cmake --build <build dir> --config RelWithDebInfo --target package   # release zips (no .pdb)
```

A dependency that includes CPack (Diligent does) reserves `package`; configure then says so and the zips build
with `--target builder-package`.

## Self-test

```bash
cmake -DBUILDER_ROOT=<this repo> -DWORK=D:/CB-tmp/builder-selftest "-DGENERATOR=Visual Studio 18 2026" -P tests/RunSelfTest.cmake
```

Keep `WORK` outside `%TEMP%`: MSBuild turns off incremental tracking there, and the asset case edits a header between
builds. Builds `tests/selftest` (a mod and an app) with every `SKYRIM_*` folder pointed inside `WORK`, then checks the
deployed layouts, the zips and the configure-time refusals. It never touches a real MO2 or tools folder. With
`BUILDER_FFDEC_JAR` set in the environment it also compiles and stages a `.swf`; without it that case is skipped, so the
self-test never downloads FFDec. It then builds two copies of `tests/asset` against one asset cache and checks that
they share an entry, that a header reached only through a precompiled header and a changed input each make a new one,
and that deleting a build tree leaves the cache intact.
