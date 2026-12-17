#!/usr/bin/env bash
# Build OnePlus 3T mainline kernel + modules + DTBs (pinned commit).
# Output: out/kernel/{Image.gz,*.dtb,modules.tar.zst,config,
#         kernel-release.txt,kernel-commit.txt,build-manifest.json,sha256sums}
set -euo pipefail
trap 'echo "::error file=scripts/build-kernel.sh,line=$LINENO,title=build-kernel failed::$BASH_COMMAND"' ERR
cd "$(dirname "$0")/.."
REPO="$PWD"
# shellcheck disable=SC1091
source config/build.env

WORK="${WORK:-$PWD/work}"
OUT="$PWD/out/kernel"
mkdir -p "$WORK" "$OUT"

[ -n "$KERNEL_COMMIT" ] || { echo "ERROR: KERNEL_COMMIT empty; pin the branch tip" >&2; exit 1; }
[ -f "$BASE_CONFIG_FILE" ] || { echo "ERROR: vendored base config $BASE_CONFIG_FILE missing" >&2; exit 1; }
if [ -n "$BASE_CONFIG_SHA256" ]; then
  echo "$BASE_CONFIG_SHA256  $BASE_CONFIG_FILE" | sha256sum -c - \
    || { echo "ERROR: base config sha256 mismatch" >&2; exit 1; }
fi

# --- fetch kernel source at the pinned commit ---
if [ ! -d "$WORK/linux/.git" ]; then
  git clone --filter=blob:none --no-checkout "$KERNEL_REPO" "$WORK/linux"
fi
cd "$WORK/linux"
git fetch --depth 1 origin "$KERNEL_COMMIT"
git checkout --detach "$KERNEL_COMMIT"
HEAD_SHA="$(git rev-parse HEAD)"
[ "$HEAD_SHA" = "$KERNEL_COMMIT" ] || {
  echo "ERROR: HEAD $HEAD_SHA != pinned $KERNEL_COMMIT" >&2; exit 1; }
echo "$HEAD_SHA" > "$OUT/kernel-commit.txt"
git log -1 --oneline > "$OUT/kernel-head.txt"
echo "kernel commit: $HEAD_SHA"
head -5 Makefile | grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL)' || true
# Suppress the git-dirty "+" in kernelrelease: scripts/setlocalversion
# appends "+" for a dirty tree even with CONFIG_LOCALVERSION_AUTO off
# (run #5: 6.12.95-msm8996+). An empty .scmversion pins the scm suffix
# to nothing, so release is exactly <version>$KERNEL_LOCALVERSION.
: > .scmversion

# Record cpuidle/ACD evidence for the artifact (acceptance, not a gate:
# ACD absence is handled by TODO + throughput gate, never faked as fixed).
{
  # cpuidle three-layer on cluster-idle branch: per-CPU PSCI/vendor SMC
  # + cluster/system domain idle (cpuidle-msm8996.c, domain-idle-states).
  test -f drivers/cpuidle/cpuidle-msm8996.c \
    && echo "cpuidle-msm8996.c (cluster/system): present" \
    || echo "cpuidle-msm8996.c (cluster/system): ABSENT - wrong branch?"
  grep -q "domain-idle-states" arch/arm64/boot/dts/qcom/msm8996.dtsi \
    && echo "domain-idle-states: present" \
    || echo "domain-idle-states: ABSENT"
  git log --oneline -30 | grep -iE 'cpuidle|idle|acd' || echo "no cpuidle/acd commits in last 30"
  # ACD half-frequency fix (upstream 69ead47d) verified NOT backported
  # to this branch 2026-12-17. Do not claim fixed: acceptance must
  # measure sustained throughput vs frequency.
  grep -q "cpu_clk_8996_leave_acd" drivers/clk/qcom/clk-cpu-8996.c \
    && echo "ACD half-freq fix: present" \
    || echo "ACD half-freq fix: ABSENT (known; TODO backport + throughput gate)"
} > "$OUT/kernel-evidence.txt" || true
cat "$OUT/kernel-evidence.txt"

# --- base config: vendored arttttt config, no silent fallback ---
cp "$REPO/$BASE_CONFIG_FILE" .config
make ARCH=arm64 olddefconfig

# --- merge fragment ---
./scripts/kconfig/merge_config.sh -m .config "$REPO/config/kernel-fragment.config" >/dev/null
make ARCH=arm64 olddefconfig

# --- assert every fragment symbol landed (y or m) ---
fail=0
while IFS= read -r line; do
  case "$line" in
    CONFIG_*=*)
      sym="${line%%=*}"
      if [ "$sym" = "CONFIG_LOCALVERSION" ]; then
        grep -qx 'CONFIG_LOCALVERSION="-msm8996"' .config \
          || { echo "::error::MISSING/WRONG: CONFIG_LOCALVERSION" >&2; fail=1; }
      elif [ "$sym" = "CONFIG_LSM" ]; then
        # String symbol: exact list, and apparmor must be named or
        # AppArmor stays inactive despite SECURITY_APPARMOR=y.
        grep -qx 'CONFIG_LSM="lockdown,yama,loadpin,safesetid,integrity,apparmor,bpf"' .config \
          || { echo "::error::MISSING/WRONG: CONFIG_LSM must include apparmor" >&2; fail=1; }
      elif ! grep -qE "^${sym}=(y|m)$" .config; then
        echo "::error::MISSING required config: $sym (wanted $line)" >&2; fail=1
      fi
      ;;
  esac
done < "$REPO/config/kernel-fragment.config"
grep -qx '# CONFIG_LOCALVERSION_AUTO is not set' .config \
  || { echo "::error::CONFIG_LOCALVERSION_AUTO must be off" >&2; fail=1; }
[ "$fail" -eq 0 ] || { echo "::error::config verification failed" >&2; exit 1; }
echo "config fragment: all symbols landed"

# --- build (native arm64 runner; ccache if available) ---
export ARCH=arm64
if command -v ccache >/dev/null 2>&1; then
  export CC="ccache gcc"
  ccache --max-size=2G >/dev/null || true
fi
set +e
make -j"$(nproc)" Image.gz dtbs modules > "$WORK/build.log" 2>&1
MAKE_RC=$?
set -e
tail -50 "$WORK/build.log"
if [ "$MAKE_RC" -ne 0 ]; then
  # Surface the exact compiler errors: annotations with file/line/title
  # (plain ::error:: did not appear in the annotations API on run #4)
  # plus the job summary, which renders on the run page.
  grep -nE 'error:|Error [0-9]|undefined reference|No such file' "$WORK/build.log" \
    | head -30 > "$WORK/errors.txt" || true
  [ -s "$WORK/errors.txt" ] || tail -30 "$WORK/build.log" > "$WORK/errors.txt"
  echo "::error file=scripts/build-kernel.sh,line=1,title=make failed rc=$MAKE_RC::see following annotations"
  while IFS= read -r l; do
    echo "::error file=scripts/build-kernel.sh,line=1,title=compiler error::$l"
  done < "$WORK/errors.txt"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      echo "## make failed rc=$MAKE_RC"
      echo '```'
      cat "$WORK/errors.txt"
      echo '--- tail ---'
      tail -30 "$WORK/build.log"
      echo '```'
    } >> "$GITHUB_STEP_SUMMARY"
  fi
  exit "$MAKE_RC"
fi

KREL="$(make -s kernelrelease)"
echo "$KREL" > "$OUT/kernel-release.txt"
echo "kernel release: $KREL"
case "$KREL" in
  *"$KERNEL_LOCALVERSION"|*"$KERNEL_LOCALVERSION"+) ;;
  *) echo "::error::kernelrelease $KREL lacks $KERNEL_LOCALVERSION suffix" >&2; exit 1 ;;
esac

# --- collect artifacts ---
cp arch/arm64/boot/Image.gz "$OUT/"
shopt -s nullglob
dtbs=(arch/arm64/boot/dts/qcom/*oneplus3t*.dtb)
[ "${#dtbs[@]}" -gt 0 ] || { echo "ERROR: no oneplus3t DTB built" >&2; exit 1; }
cp "${dtbs[@]}" "$OUT/"
cp .config "$OUT/config"

# Display-off default DTBs + display-retained fallback DTBs.
# Default: mdp/mdss/dsi/panel disabled (headless, GPU render node only).
# Fallback: original DTB (display path retained) if renderD128 missing.
# Hard assertions: display-off must differ from display-on and every
# targeted node must read back status=disabled, else the build fails.
command -v fdtput >/dev/null 2>&1 && command -v fdtdump >/dev/null 2>&1 && command -v fdtget >/dev/null 2>&1 || {
  echo "ERROR: fdtput/fdtdump/fdtget required for display-off DTBs" >&2; exit 1; }
for dtb in "$OUT"/*oneplus3t*.dtb; do
  case "$dtb" in *-display-off.dtb|*-display-on.dtb) continue ;; esac
  base="$(basename "$dtb" .dtb)"
  cp "$dtb" "$OUT/$base-display-on.dtb"
  cp "$dtb" "$OUT/$base-display-off.dtb"
  fdtdump "$dtb" > "$WORK/dump.dts"
  python3 - "$WORK/dump.dts" > "$WORK/display-nodes.txt" <<'PYEOF'
import re, sys
text = open(sys.argv[1], errors="ignore").read()
# fdtdump root line is "/ {" which the node regex does not capture,
# so the stack holds real path components only (soc/...).
path = []
compat_re = re.compile(r'compatible\s*=\s*"([^"]+)"')
node_re = re.compile(r'^\s*([A-Za-z0-9_@,.\-]+)\s*\{')
for line in text.splitlines():
    m = node_re.match(line)
    if m and "{" in line:
        path.append(m.group(1))
    cm = compat_re.search(line)
    if cm and path:
        c = cm.group(1).lower()
        if any(k in c for k in ("mdss", "mdp", "dsi", "panel", "s6e3fa")) and "gpu" not in c:
            print("/" + "/".join(path))
    if line.strip() == "};" and path:
        path.pop()
PYEOF
  [ -s "$WORK/display-nodes.txt" ] || {
    echo "ERROR: no display nodes found in $base" >&2; exit 1; }
  while IFS= read -r node; do
    [ -n "$node" ] || continue
    fdtput -t s "$OUT/$base-display-off.dtb" "$node" status disabled
    got="$(fdtget -t s "$OUT/$base-display-off.dtb" "$node" status)"
    [ "$got" = "disabled" ] || {
      echo "ERROR: $base $node status=$got, expected disabled" >&2; exit 1; }
    echo "display-off: $base $node disabled"
  done < "$WORK/display-nodes.txt"
  on_hash="$(sha256sum "$OUT/$base-display-on.dtb" | cut -d' ' -f1)"
  off_hash="$(sha256sum "$OUT/$base-display-off.dtb" | cut -d' ' -f1)"
  [ "$on_hash" != "$off_hash" ] || {
    echo "ERROR: $base display-off identical to display-on" >&2; exit 1; }
  rm -f "$dtb"
done
ls -lh "$OUT"/*.dtb

rm -rf "$WORK/modroot"
make modules_install INSTALL_MOD_PATH="$WORK/modroot" INSTALL_MOD_STRIP=1 >/dev/null
[ -d "$WORK/modroot/lib/modules/$KREL" ] || {
  echo "ERROR: modules dir $KREL missing after modules_install" >&2; exit 1; }
[ -s "$WORK/modroot/lib/modules/$KREL/modules.dep" ] || {
  echo "ERROR: modules.dep empty" >&2; exit 1; }
tar --zstd -cf "$OUT/modules.tar.zst" -C "$WORK/modroot" lib/modules

# --- manifest + hashes ---
python3 - "$OUT" "$KERNEL_COMMIT" "$KREL" <<'PYEOF'
import hashlib, json, pathlib, sys
out, commit, krel = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
files = {}
for p in sorted(out.iterdir()):
    if p.is_file() and p.name not in ("build-manifest.json", "sha256sums"):
        files[p.name] = hashlib.sha256(p.read_bytes()).hexdigest()
(out / "build-manifest.json").write_text(json.dumps(
    {"kernel_commit": commit, "kernel_release": krel, "files": files},
    indent=2) + "\n")
PYEOF
(cd "$OUT" && sha256sum ./* > sha256sums)
ls -lh "$OUT"
