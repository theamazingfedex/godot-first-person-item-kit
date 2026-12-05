#!/usr/bin/env bash
# Runs addons/item_kit's own checks in a clean temporary project that holds
# only the addon, to prove it works with nothing else.
#
#   tools/item_kit_check.sh                         (from the repository root)
#   GODOT=/path/to/godot tools/item_kit_check.sh
#   CHECKS="settings_check catalog_check" tools/item_kit_check.sh   (a subset)
#   EXTRA_ADDONS="/path/to/gothrough-godot/addons/impossible_portals" tools/item_kit_check.sh
#       (also copies other addons in: Impossible Portals, for the bridge check)
#
# Without EXTRA_ADDONS, the run also fails on any error or warning about
# portals or travelers: Item Kit must work with no portals addon installed.
#
# Each check runs headless, capped at 60 s. Exits non-zero if anything fails.
set -u
GODOT="${GODOT:-godot}"
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
mkdir -p "$tmp/addons"
cp -r "$root/addons/item_kit" "$tmp/addons/"
for extra in ${EXTRA_ADDONS:-}; do
	cp -r "$extra" "$tmp/addons/"
done
cat > "$tmp/project.godot" <<'EOF'
config_version=5

[application]

config/name="item_kit clean check"

[physics]

3d/physics_engine="Jolt Physics"
common/physics_interpolation=true
EOF

"$GODOT" --headless --path "$tmp" --import > "$tmp/import.log" 2>&1
failed=0
if grep -qiE "missing (dependency|dependencies)|Failed loading resource|Parse Error|SCRIPT ERROR" "$tmp/import.log" \
		|| { [ -z "${EXTRA_ADDONS:-}" ] && grep -qiE "(WARNING|ERROR).*(portal|traveler)" "$tmp/import.log"; }; then
	echo "FAIL import"
	grep -iE "missing|Failed loading|Parse Error" "$tmp/import.log" | head -20
	failed=1
fi

checks="${CHECKS:-}"
if [ -z "$checks" ]; then
	for f in "$tmp"/addons/item_kit/tests/*_check.gd; do
		checks="$checks $(basename "$f" .gd)"
	done
fi
for name in $checks; do
	echo "== $name"
	out=$(timeout 60 "$GODOT" --headless --path "$tmp" --script "res://addons/item_kit/tests/$name.gd" 2>&1)
	status=$?
	echo "$out" | grep -v "^Godot Engine" | grep -v "^\s*$"
	if [ "$status" -ne 0 ]; then
		echo "FAIL $name (exit $status)"
		failed=1
	fi
	if echo "$out" | grep -q "SCRIPT ERROR"; then
		echo "FAIL $name raised a script error"
		failed=1
	fi
	# Without the portals addon, nothing may complain about portals: the
	# integration must stay optional.
	if [ -z "${EXTRA_ADDONS:-}" ] && echo "$out" | grep -iE "(WARNING|ERROR).*(portal|traveler)" | grep -q .; then
		echo "FAIL $name warned about portals without the portals addon"
		failed=1
	fi
done
rm -rf "$tmp"
if [ "$failed" -eq 0 ]; then echo "ALL ITEM KIT CHECKS PASSED"; else echo "SOME ITEM KIT CHECKS FAILED"; fi
exit $failed
