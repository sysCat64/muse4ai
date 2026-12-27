#!/bin/bash
# Verify the actual distribution, including the framework and all helper binaries.
set -euo pipefail
version=$(node -p "require('./package.json').version")
name="Muse4AI-${version}-mac-x64"
archive="$PWD/release/$name.zip"
(cd release && shasum -a 256 -c "$name.zip.sha256")
unzip -tq "$archive"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ditto -x -k "$archive" "$tmp"
app="$tmp/$name/Muse4AI.app"
main="$app/Contents/MacOS/Muse4AI"
framework="$app/Contents/Frameworks/Electron Framework.framework/Versions/A/Electron Framework"
test -x "$main"
test -f "$framework"
lipo "$main" -verify_arch x86_64
lipo "$framework" -verify_arch x86_64
count=0
while IFS= read -r -d '' binary; do
  if [[ $(file -b "$binary") == *Mach-O* ]]; then
    echo "Checking ${binary#"$app"/}"
    lipo "$binary" -verify_arch x86_64
    count=$((count + 1))
  fi
done < <(find "$app" -type f -print0)
# Check native modules inside app.asar as well as files on disk.
ASAR_PATH="$app/Contents/Resources/app.asar" NATIVE_DIR="$tmp" node --input-type=module <<'NODE'
import { listPackage, extractFile } from "@electron/asar";
import { writeFileSync } from "node:fs";
import { join } from "node:path";
const archive = process.env.ASAR_PATH;
let i = 0;
for (const entry of listPackage(archive)) {
  if (!/\.(node|dylib|so)$/.test(entry)) continue;
  console.log(`Checking asar native module ${entry}`);
  writeFileSync(join(process.env.NATIVE_DIR, `native-${i++}.bin`), extractFile(archive, entry));
}
NODE
for binary in "$tmp"/native-*.bin; do
  [ -f "$binary" ] || continue
  lipo "$binary" -verify_arch x86_64
done
# Helper executables are nested in their own .app bundles.
test "$count" -gt 2
test -x "$app/Contents/Frameworks/Muse4AI Helper.app/Contents/MacOS/Muse4AI Helper"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv --verbose=2 "$app" 2>&1 | tee "$tmp/signature.txt"
grep -q 'Signature=adhoc' "$tmp/signature.txt"
echo "Verified $count Mach-O files"
