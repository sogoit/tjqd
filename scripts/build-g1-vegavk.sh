#!/bin/sh
# G1UltraVK CI build: JimVulkan r11 + VegaVK 1.2.3-exp patches.
#
# usage: sh scripts/build-g1-vegavk.sh <android-ndk> [variant]
#
# variant:
#   theirs  r11 + VegaVK patches, 3-way merge; conflicting hunks take VegaVK
#   ours    r11 + VegaVK patches, 3-way merge; conflicting hunks take r11
#   vegavk  exact VegaVK 1.2.3-exp baseline (JimVulkan v1.6.0 + all patches)
#   r11     exact JimVulkan r11 baseline (v1.7.0, no VegaVK patches)
#
# outputs:
#   dist/G1UltraVK-<variant>-<label>.zip (+ .sha256)
#   ci-report/   (merge logs, conflict report, build log, BUILD_INFO)
#
# The script deletes ci-work/, ci-report/ and dist/ before it starts.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NDK=${1:-${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}}
VARIANT=${2:-${VARIANT:-theirs}}

case "$VARIANT" in
    theirs|ours|vegavk|r11) ;;
    *) echo "error: variant must be theirs, ours, vegavk or r11 (got: $VARIANT)" >&2; exit 2 ;;
esac

if [ -z "$NDK" ] || [ ! -d "$NDK" ]; then
    echo "error: pass the Android NDK path (r29 or newer) as argument 1" >&2
    exit 2
fi

for tool in git python3 meson ninja pkg-config glslangValidator; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: required tool not found in PATH: $tool" >&2
        exit 2
    fi
done

# Pinned upstream revisions (do not change without re-reading docs).
JIM_REPO=${JIM_REPO:-https://github.com/JimVulkan/mali-panvk.git}
VEGAVK_REPO=${VEGAVK_REPO:-https://github.com/DavidVega707/VegaVK.git}
JIM_R11=${JIM_R11:-f43437501d8cd8c0733327adaf87d818d86ce64b}   # v1.7.0 = r11
JIM_BASE=${JIM_BASE:-58f2c55854bd48b18df756edb11f187af9cd2fde} # v1.6.0 = r10 (merge base)
VEGAVK_COMMIT=${VEGAVK_COMMIT:-3b22d9f8c79c2b5bef4fc08ee9549f28277f22bb} # tag 1.2.3 = 1.2.3-exp
VERSION_LABEL=${VERSION_LABEL:-27.0.0-devel}

WORK=${WORK_DIR:-$ROOT/ci-work}
REPORT=$ROOT/ci-report

# This script is meant for a clean CI checkout. Guard the paths we delete.
case "$WORK" in
    "$ROOT"/*) ;;
    *) echo "error: WORK_DIR must be inside $ROOT" >&2; exit 2 ;;
esac
rm -rf "$WORK" "$REPORT" "$ROOT/dist"
mkdir -p "$WORK" "$REPORT" "$ROOT/dist"

JIM="$WORK/mali-panvk"
VEGAVK="$WORK/VegaVK"

{
    echo "variant: $VARIANT"
    echo "r11 request: $JIM_R11"
    echo "r10 base: $JIM_BASE"
    echo "VegaVK commit request: $VEGAVK_COMMIT"
    echo "started (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$REPORT/summary.txt"

echo "== Variant: $VARIANT =="

if ! git clone --quiet "$JIM_REPO" "$JIM"; then
    echo "error: could not clone $JIM_REPO" >&2
    exit 1
fi
if ! git clone --quiet "$VEGAVK_REPO" "$VEGAVK"; then
    echo "error: could not clone $VEGAVK_REPO" >&2
    exit 1
fi

git -C "$JIM" config user.name "g1ultravk-ci"
git -C "$JIM" config user.email "g1ultravk-ci@users.noreply.github.com"

git -C "$JIM" cat-file -e "$JIM_R11^{commit}"
git -C "$JIM" cat-file -e "$JIM_BASE^{commit}"
git -C "$VEGAVK" checkout --quiet "$VEGAVK_COMMIT"
git -C "$VEGAVK" rev-parse HEAD > "$REPORT/vegavk-commit.txt"

echo "== 1/4 Apply VegaVK 1.2.3-exp patches onto JimVulkan v1.6.0 =="
git -C "$JIM" checkout --quiet -B vegavk "$JIM_BASE"
: > "$REPORT/vegapatch-apply.log"
for patch in "$VEGAVK"/patches/*.patch "$VEGAVK"/patches/exp/*.patch; do
    [ -f "$patch" ] || continue
    echo "apply $(basename -- "$patch")" | tee -a "$REPORT/vegapatch-apply.log"
    if ! git -C "$JIM" am --no-gpg-sign --3way "$patch" >> "$REPORT/vegapatch-apply.log" 2>&1; then
        echo "error: git am failed for $patch; see ci-report/vegapatch-apply.log" >&2
        tail -n 60 "$REPORT/vegapatch-apply.log" >&2
        exit 1
    fi
done
git -C "$JIM" rev-list --count "$JIM_BASE"..vegavk > "$REPORT/vegapatch-commit-count.txt"
echo "VegaVK branch: $(git -C "$JIM" rev-parse vegavk)" >> "$REPORT/summary.txt"

if [ "$VARIANT" = "vegavk" ]; then
    git -C "$JIM" checkout --quiet -B build vegavk
    echo "chosen tree: VegaVK 1.2.3-exp baseline (v1.6.0 + patches, no r11 merge)" >> "$REPORT/summary.txt"
elif [ "$VARIANT" = "r11" ]; then
    git -C "$JIM" checkout --quiet -B build "$JIM_R11"
    echo "chosen tree: JimVulkan r11 baseline (v1.7.0, no VegaVK patches)" >> "$REPORT/summary.txt"
else
    echo "== 2/4 Merge VegaVK branch with r11 (clean attempt, then -X $VARIANT) =="
    git -C "$JIM" checkout --quiet -B build "$JIM_R11"
    : > "$REPORT/conflict-files.txt"
    echo "(no conflicts)" > "$REPORT/conflict-files.txt"

    if git -C "$JIM" merge --no-edit vegavk > "$REPORT/merge-clean.log" 2>&1; then
        echo "clean 3-way merge (no conflicts)" >> "$REPORT/summary.txt"
    else
        echo "clean merge had conflicts; recording them, then retrying with -X $VARIANT" >> "$REPORT/summary.txt"
        git -C "$JIM" diff --name-only --diff-filter=U | sort -u > "$REPORT/conflict-files.txt" || true
        git -C "$JIM" diff > "$REPORT/clean-merge-conflicts.diff" 2>/dev/null || true
        git -C "$JIM" merge --abort
        git -C "$JIM" checkout --quiet -B build "$JIM_R11"
        if ! git -C "$JIM" merge --no-edit -X "$VARIANT" vegavk > "$REPORT/merge-$VARIANT.log" 2>&1; then
            echo "error: merge -X $VARIANT failed; see ci-report/merge-$VARIANT.log" >&2
            tail -n 60 "$REPORT/merge-$VARIANT.log" >&2
            exit 1
        fi
        echo "merged with -X $VARIANT (conflict hunks resolved toward $VARIANT)" >> "$REPORT/summary.txt"
    fi
fi

# -X ours only takes r11 for the conflicting hunks. Remaining VegaVK additions
# in the same files (including auto-merged headers) often use struct layouts
# or function signatures that r11's hunks deliberately do not provide, so that
# mix does not compile (push sets, command meta, kbase, ...). Make the ours
# variant coherent by taking r11's whole file for every path that BOTH sides
# changed; files only VegaVK changed still carry its independent patches.
if [ "$VARIANT" = "ours" ]; then
    git -C "$JIM" diff --name-only "$JIM_BASE" "$JIM_R11" | sort -u > "$WORK/r11-files.txt"
    git -C "$JIM" diff --name-only "$JIM_BASE" vegavk | sort -u > "$WORK/vegavk-files.txt"
    comm -12 "$WORK/r11-files.txt" "$WORK/vegavk-files.txt" > "$WORK/both-files.txt"
    echo "ours: taking the full r11 file for every path both sides changed ($(wc -l < "$WORK/both-files.txt") paths)" >> "$REPORT/summary.txt"
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        # These two headers auto-merged cleanly and carry the VegaVK helper
        # pan_nir_load_va_buf_texel / PAN_BUF_CVT_TAG_* needed by
        # pan_nir_lower_tex.c. Taking r11's file here removed that helper.
        case "$rel" in
            src/panfrost/compiler/pan_nir.h|src/panfrost/compiler/pan_compiler.h)
                continue
                ;;
        esac
        if git -C "$JIM" cat-file -e "$JIM_R11:$rel" 2>/dev/null; then
            git -C "$JIM" checkout "$JIM_R11" -- "$rel"
        fi
    done < "$WORK/both-files.txt"
    # These VegaVK-only files pair with headers whose whole files above are
    # r11's now: the two command-meta/descriptor .c implementations and the
    # panvk_cmd_draw.h inline helper signature. Keep them on r11 too.
    for rel in \
        src/panfrost/vulkan/panvk_vX_cmd_desc_state.c \
        src/panfrost/vulkan/panvk_vX_cmd_meta.c \
        src/panfrost/vulkan/panvk_cmd_draw.h; do
        git -C "$JIM" checkout "$JIM_R11" -- "$rel"
    done
    echo "ours: additionally took r11 panvk_vX_cmd_desc_state.c, panvk_vX_cmd_meta.c and panvk_cmd_draw.h" >> "$REPORT/summary.txt"
fi

if [ -n "$(git -C "$JIM" ls-files -u)" ]; then
    echo "error: unresolved merge entries remain" >&2
    git -C "$JIM" ls-files -u >&2
    exit 1
fi

# Optional extra patches supplied later by the maintainer: put *.patch files
# in <repo>/extra-patches/ (sorted by name) and they are applied on top of the
# chosen tree before the build. No extra patches are shipped by default.
EXTRA=${EXTRA_PATCH_DIR:-$ROOT/extra-patches}
if [ -d "$EXTRA" ]; then
    for patch in "$EXTRA"/*.patch; do
        [ -f "$patch" ] || continue
        echo "applying extra patch $(basename -- "$patch")" | tee -a "$REPORT/extra-patches.log"
        git -C "$JIM" apply --check "$patch"
        git -C "$JIM" apply "$patch"
        git -C "$JIM" diff --stat > "$REPORT/extra-patches-stat.txt" || true
    done
fi

git -C "$JIM" rev-parse HEAD > "$REPORT/final-commit.txt"
git -C "$JIM" diff --stat > "$REPORT/final-uncommitted-stat.txt" || true
git -C "$JIM" log --oneline --max-count=12 > "$REPORT/git-log-head.txt" || true

# Automatic 3-way merge artefacts in kbase_kmod.c: both sides added a
# dmabuf_fd member and r11-only callsites name wake_fd/flush_every_call.
# Apply the minimal textual reconciliation to the two hybrid variants only.
# The Python fixup is embedded here so the build needs no extra source file.
if [ "$VARIANT" = "theirs" ] || [ "$VARIANT" = "ours" ]; then
    cat > "$WORK/merge-fixups.py" <<'KBASE_FIXUP_PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
path = root / "src" / "panfrost" / "lib" / "kmod" / "kbase_kmod.c"
text = path.read_text(encoding="utf-8")
original = text

# struct kbase_kmod_bo: remove duplicate int dmabuf_fd; keep the first.
m = re.search(r"(?ms)^struct kbase_kmod_bo \{.*?^\};", text)
if not m:
    print("fixup: struct kbase_kmod_bo not found")
else:
    block = m.group(0)
    lines = block.splitlines(True)
    inds = [i for i, line in enumerate(lines)
            if re.fullmatch(r"[ \t]*int dmabuf_fd;[ \t]*\r?\n?", line)]
    if len(inds) > 1:
        for i in reversed(inds[1:]):
            del lines[i]
        block = "".join(lines)
        text = text[:m.start()] + block + text[m.end():]
        print("fixup: removed %d duplicate dmabuf_fd member(s)" % (len(inds) - 1))
    else:
        print("fixup: dmabuf_fd member count OK (%d)" % len(inds))

# struct kbase_csf_dev: -X theirs has VegaVK fields (wake_efd/direct_waiters);
# r11-only callsites still use wake_fd and flush_every_call.
m = re.search(r"(?ms)^struct kbase_csf_dev \{.*?^\};", text)
if not m:
    print("fixup: struct kbase_csf_dev not found")
else:
    block = m.group(0)
    if "int wake_efd;" in block and "int wake_fd;" not in block:
        mm = re.search(r"(?m)^([ \t]*)bool thread_started, stop, dead;[ \t]*$", block)
        if mm:
            indent = mm.group(1)
            ins = "\n" + indent + "int wake_fd;" + "\n" + indent + "bool flush_every_call;"
            block = block[:mm.end()] + ins + block[mm.end():]
            text = text[:m.start()] + block + text[m.end():]
            print("fixup: added wake_fd and flush_every_call to kbase_csf_dev")
        else:
            print("fixup: thread_started,stop,dead anchor not found")
    elif "int wake_fd;" in block and "int wake_efd;" not in block:
        # -X ours keeps r11's struct while non-conflicting VegaVK code still
        # references VegaVK's fields. Add those fields so that side compiles.
        mm = re.search(r"(?m)^([ \t]*)bool thread_started, stop;[ \t]*$", block)
        if mm:
            indent = mm.group(1)
            extra = ["int fd;", "int wake_efd;", "int wake_pending;", "int refs;",
                     "unsigned direct_waiters;", "unsigned cond_waiters;",
                     "bool direct_cooldown;", "bool dead;"]
            ins = "\n" + "\n".join(indent + x for x in extra)
            block = block[:mm.end()] + ins + block[mm.end():]
            text = text[:m.start()] + block + text[m.end():]
            print("fixup: added VegaVK fields to r11 kbase_csf_dev")
        else:
            print("fixup: r11 thread_started,stop anchor not found")
    else:
        print("fixup: kbase_csf_dev fields already compatible")

# -X ours chose r11's poll loop in kbase_csf_thread (pfds[]) while a shared
# callsite further down still names VegaVK's 'pr' and 'pfd'. Bind pr to the
# same poll result and read the master fd through pfds[0].
if "struct pollfd pfds[2]" in text and "pfd.revents" in text:
    text, npoll = re.subn(
        r"(?m)^([ \t]*)if \(poll\(pfds, npfds, busy \? 2 : 50\) > 0 && npfds == 2 && \(pfds\[1\]\.revents & POLLIN\)\) \{",
        r"\1const int pr = poll(pfds, npfds, busy ? 2 : 50);\n\1if (pr > 0 && npfds == 2 && (pfds[1].revents & POLLIN)) {",
        text, count=1)
    nref = text.count("(pr > 0 && (pfd.revents & POLLIN))")
    text = text.replace("(pr > 0 && (pfd.revents & POLLIN))",
                        "(pr > 0 && (pfds[0].revents & POLLIN))")
    print("fixup: ours poll loop patched (poll=%d, refs=%d)" % (npoll, nref))

if text != original:
    path.write_text(text, encoding="utf-8")
print("fixup: done, changed=%s" % (text != original))

# ours took r11's whole panvk_cmd_draw.h to match r11's draw implementations,
# which also removed VegaVK's declaration of flush_tess_coalesce. Other
# VegaVK-only files still call it. r11 does not build VegaVK's coalesced-tess
# state, so a no-op stub is the compatible definition.
dp = root / "src" / "panfrost" / "vulkan" / "panvk_cmd_draw.h"
dt = dp.read_text(encoding="utf-8")
if "flush_tess_coalesce" in dt:
    print("fixup: cmd_draw tess-coalesce helper already present")
else:
    cut = dt.rfind("\n#endif")
    if cut > 0:
        stub = ("\nstatic inline void\n"
                "panvk_per_arch(flush_tess_coalesce)(struct panvk_cmd_buffer *cmdbuf)\n"
                "{\n"
                "   (void)cmdbuf;\n"
                "}\n")
        dt = dt[:cut] + stub + dt[cut:]
        dp.write_text(dt, encoding="utf-8")
        print("fixup: added no-op flush_tess_coalesce stub for r11 cmd_draw.h")
    else:
        print("fixup: cmd_draw.h include guard anchor not found")

# VegaVK 0018 renames pan_props' pan_compute_max_thread_count to
# pan_compute_max_threads_per_core (same two-arg signature). r11's restored
# csf/panvk_cmd_buffer.h still calls the old name; map that one call site.
cb = root / "src" / "panfrost" / "vulkan" / "csf" / "panvk_cmd_buffer.h"
ct = cb.read_text(encoding="utf-8")
if "pan_compute_max_thread_count(" in ct:
    ct = ct.replace("pan_compute_max_thread_count(",
                    "pan_compute_max_threads_per_core(")
    cb.write_text(ct, encoding="utf-8")
    print("fixup: mapped pan_compute_max_thread_count to VegaVK's renamed helper")
else:
    print("fixup: pan_compute_max_thread_count call not present")

# With -X theirs, panvk_mempool.h has VegaVK's shared-pool fields (no
# 'retained'), while the common inline panvk_bo_pool_init() kept r11's
# bo_pool->retained = 0 line. Drop the now-stale initialisation; the
# memset above it already zeroes the whole pool struct.
mp = root / "src" / "panfrost" / "vulkan" / "panvk_mempool.h"
mt = mp.read_text(encoding="utf-8")
mt2, n = re.subn(r"(?m)^[ \t]*bo_pool->retained = 0;[ \t]*\r?\n", "", mt, count=1)
if n:
    mp.write_text(mt2, encoding="utf-8")
    print("fixup: removed stale bo_pool->retained initialisation")
else:
    print("fixup: no stale bo_pool->retained initialisation")

# panvk_bc_emu.c: both branches added the same UNORM8 switch cases at two
# different positions, so the 3-way merge kept both copies. Drop any repeats
# of this block, keeping the first.
bc = root / "src" / "panfrost" / "vulkan" / "panvk_bc_emu.c"
bt = bc.read_text(encoding="utf-8")
case_pat = re.compile(
    r"(?m)^[ \t]*case VK_FORMAT_R8G8B8A8_UNORM:[ \t]*\r?\n"
    r"[ \t]*case VK_FORMAT_R8G8B8A8_SRGB:[ \t]*\r?\n"
    r"[ \t]*return PANVK_BC_EMU_UNORM8;[ \t]*\r?\n")
hits = list(case_pat.finditer(bt))
if len(hits) > 1:
    for mm in reversed(hits[1:]):
        bt = bt[:mm.start()] + bt[mm.end():]
    bc.write_text(bt, encoding="utf-8")
    print("fixup: removed %d duplicate UNORM8 case block(s)" % (len(hits) - 1))
else:
    print("fixup: UNORM8 case block count OK (%d)" % len(hits))
KBASE_FIXUP_PY
    if ! python3 "$WORK/merge-fixups.py" "$JIM" > "$REPORT/merge-fixups.log" 2>&1; then
        echo "error: merge-fixups.py failed; see ci-report/merge-fixups.log" >&2
        tail -n 60 "$REPORT/merge-fixups.log" >&2
        exit 1
    fi
    cat "$REPORT/merge-fixups.log"

    # r11 and VegaVK both changed the gralloc libc++ __config_site. The
    # automatic merge combines incompatible libc++ thread settings and NDK
    # r29 then cannot find std::mutex / std::sstream. r11's copy is the one
    # its README says works with r29; restore it for hybrid builds.
    if git -C "$JIM" show "$JIM_R11:android/gralloc/abi_override/c++/v1/__config_site" \
        > "$JIM/android/gralloc/abi_override/c++/v1/__config_site"; then
        echo "fixup: restored r11 gralloc __config_site for NDK r29" | tee -a "$REPORT/merge-fixups.log"
    else
        echo "error: could not restore r11 gralloc __config_site" >&2
        exit 1
    fi
fi

echo "== 3/4 Build libvulkan_panfrost.so =="
if ! ( cd "$JIM" && sh ./build.sh "$NDK" ) > "$REPORT/build.log" 2>&1; then
    echo "error: upstream build.sh failed; last 120 lines of ci-report/build.log:" >&2
    tail -n 120 "$REPORT/build.log" >&2
    exit 1
fi
tail -n 20 "$REPORT/build.log"

UPSTREAM_ZIP=
for candidate in "$JIM"/dist/mali-panvk-*.zip; do
    [ -f "$candidate" ] || continue
    if [ -z "$UPSTREAM_ZIP" ] || [ "$candidate" -nt "$UPSTREAM_ZIP" ]; then
        UPSTREAM_ZIP=$candidate
    fi
done
if [ -z "$UPSTREAM_ZIP" ]; then
    echo "error: upstream build.sh did not produce dist/mali-panvk-*.zip" >&2
    exit 1
fi

echo "== 4/4 Package the G1UltraVK zip =="
{
    echo "variant: $VARIANT"
    echo "build commit: $(cat "$REPORT/final-commit.txt")"
    echo "r11 commit: $JIM_R11"
    echo "r10 base commit: $JIM_BASE"
    echo "VegaVK commit: $(cat "$REPORT/vegavk-commit.txt")"
    echo "built (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "upstream zip: $(basename -- "$UPSTREAM_ZIP")"
    echo "upstream VERSION: $(cat "$JIM/VERSION" 2>/dev/null || echo unknown)"
} > "$REPORT/BUILD_INFO.txt"

python3 "$ROOT/scripts/package-g1-vegavk.py" \
    "$UPSTREAM_ZIP" "$ROOT/dist" "$VARIANT" "$REPORT/BUILD_INFO.txt" "$VERSION_LABEL"

echo
echo "Done. Artifacts:"
ls -l "$ROOT/dist"
echo "Report: $REPORT"
