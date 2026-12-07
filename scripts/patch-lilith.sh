#!/usr/bin/env bash
set -euo pipefail

LILITH_DIR="${1:-$HOME/lilithtest}"
LILITH_C="$LILITH_DIR/src/lilith.c"

if [ ! -f "$LILITH_C" ]; then
    echo "Error: Could not find $LILITH_C"
    echo "Usage: $0 [/path/to/lilith-source]"
    exit 1
fi

python3 - "$LILITH_DIR" << 'PY'
import os, re, shutil, subprocess, sys

lilith_dir = os.path.abspath(sys.argv[1])
lilith_c = os.path.join(lilith_dir, "src/lilith.c")

with open(lilith_c, "r") as f:
    src = f.read()

# Strip any previous clurz_* declarations, functions, or calls
lines = src.splitlines(keepends=True)
cleaned = []
i = 0
while i < len(lines):
    line = lines[i]
    if re.match(r'^\s*clurz_[a-zA-Z0-9_]+\s*\([^;]*\)\s*;\s*$', line):
        i += 1
        continue
    if re.match(r'^\s*static\b.*\bclurz_[a-zA-Z0-9_]+\b.*;\s*$', line):
        i += 1
        continue
    sig_window = line + (lines[i + 1] if i + 1 < len(lines) else "")
    if (
        re.match(r'^\s*static\b', line)
        and re.search(r'\bclurz_[a-zA-Z0-9_]+\s*\(', sig_window)
        and ';' not in sig_window.split(')')[0]
    ):
        depth = 0
        opened = False
        while i < len(lines):
            depth += lines[i].count('{') - lines[i].count('}')
            if '{' in lines[i]:
                opened = True
            i += 1
            if opened and depth <= 0:
                break
        continue
    cleaned.append(line)
    i += 1

src_clean = "".join(cleaned)

m_rm = re.search(
    r'\bvoid\s+rendermon\s*\(\s*struct\s+wl_listener\s*\*\s*listener\s*,\s*void\s*\*\s*data\s*\)\s*\{',
    src_clean,
)
if not m_rm:
    print("ERROR: Could not locate rendermon() definition in src/lilith.c")
    raise SystemExit(1)

target_call = "if (!wlr_scene_output_build_state(m->scene_output, &pending, NULL))"
call_pos = src_clean.find(target_call, m_rm.start())
if call_pos == -1:
    print("ERROR: Could not locate wlr_scene_output_build_state() inside rendermon()")
    raise SystemExit(1)

drm_ctm_helper = """
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <xf86drm.h>
#include <xf86drmMode.h>
#include <wlr/backend.h>

static time_t clurz_ctm_sec = 0;
static long clurz_ctm_nsec = 0;

static uint64_t
clurz_to_s31_32(double val)
{
	uint64_t mag;
	if (val < 0.0) {
		mag = (uint64_t)llround(-val * 4294967296.0);
		return (1ULL << 63) | (mag & 0x7FFFFFFFFFFFFFFFULL);
	}
	mag = (uint64_t)llround(val * 4294967296.0);
	return mag & 0x7FFFFFFFFFFFFFFFULL;
}

static void
clurz_set_drm_ctm(const float mat[9])
{
	int drm_fd;
	drmModeRes *drm_res;
	struct drm_color_ctm ctm_data;
	uint32_t blob_id = 0;
	int ci, pi, applied = 0;

	if (!backend)
		return;

	drm_fd = wlr_backend_get_drm_fd(backend);
	if (drm_fd < 0)
		return;

	for (ci = 0; ci < 9; ci++)
		ctm_data.matrix[ci] = clurz_to_s31_32((double)mat[ci]);

	if (drmModeCreatePropertyBlob(drm_fd, &ctm_data, sizeof(ctm_data), &blob_id) != 0)
		return;

	drm_res = drmModeGetResources(drm_fd);
	if (drm_res) {
		for (ci = 0; ci < drm_res->count_crtcs; ci++) {
			uint32_t crtc_id = drm_res->crtcs[ci];
			drmModeObjectProperties *props =
				drmModeObjectGetProperties(drm_fd, crtc_id, DRM_MODE_OBJECT_CRTC);
			if (!props)
				continue;
			for (pi = 0; pi < (int)props->count_props; pi++) {
				drmModePropertyRes *prop = drmModeGetProperty(drm_fd, props->props[pi]);
				if (prop) {
					if (strcmp(prop->name, "CTM") == 0) {
						if (drmModeObjectSetProperty(drm_fd, crtc_id,
								DRM_MODE_OBJECT_CRTC, prop->prop_id, blob_id) == 0) {
							applied++;
						}
					}
					drmModeFreeProperty(prop);
				}
			}
			drmModeFreeObjectProperties(props);
		}
		drmModeFreeResources(drm_res);
	}

	drmModeDestroyPropertyBlob(drm_fd, blob_id);
	wlr_log(WLR_INFO, "clurz: applied DRM CRTC CTM to %d CRTC(s)", applied);
}

static void
clurz_poll_ctm(void)
{
	static char cpath[512] = {0};
	struct stat cst;
	FILE *cf;
	float cmat[9];

	if (!cpath[0]) {
		const char *state_home = getenv("XDG_STATE_HOME");
		const char *home = getenv("HOME");
		if (state_home && state_home[0])
			snprintf(cpath, sizeof(cpath), "%s/clurz/ctm", state_home);
		else if (home && home[0])
			snprintf(cpath, sizeof(cpath), "%s/.local/state/clurz/ctm", home);
		else
			return;
	}

	if (stat(cpath, &cst) != 0)
		return;

	if (cst.st_mtim.tv_sec == clurz_ctm_sec && cst.st_mtim.tv_nsec == clurz_ctm_nsec)
		return;

	clurz_ctm_sec = cst.st_mtim.tv_sec;
	clurz_ctm_nsec = cst.st_mtim.tv_nsec;

	cf = fopen(cpath, "r");
	if (!cf)
		return;

	if (fscanf(cf, "%f %f %f %f %f %f %f %f %f",
			&cmat[0], &cmat[1], &cmat[2],
			&cmat[3], &cmat[4], &cmat[5],
			&cmat[6], &cmat[7], &cmat[8]) == 9) {
		clurz_set_drm_ctm(cmat);
	}
	fclose(cf);
}
"""

bak = lilith_c + ".bak"
shutil.copy2(lilith_c, bak)

patched = (
    src_clean[:m_rm.start()]
    + drm_ctm_helper
    + src_clean[m_rm.start():call_pos]
    + "clurz_poll_ctm();\n    "
    + src_clean[call_pos:]
)

with open(lilith_c, "w") as f:
    f.write(patched)

if subprocess.run(["make", "-C", lilith_dir]).returncode != 0:
    print("BUILD_FAILED: Restoring backup")
    shutil.copy2(bak, lilith_c)
    raise SystemExit(1)

subprocess.run(["sudo", "make", "-C", lilith_dir, "install"], check=True)
print("SUCCESS: Patched, built, and installed LilithWM with DRM CRTC CTM support.")
PY
