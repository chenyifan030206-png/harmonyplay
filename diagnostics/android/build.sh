#!/usr/bin/env bash
# Offline Android build, Linux + JDK 17/21. Supply local, verified SDK/dependency paths.
set -euo pipefail
cd "$(dirname "$0")"
root="$PWD"
: "${ANDROID_JAR:?path to platform 35 android.jar}"
: "${BT:?path to Android Build Tools 35.0.0}"
: "${DEPS:?path to directory containing pinned .aar and annotation .jar}"
: "${OUT:?output directory outside this project}"
: "${TEST_KEY:?private debug key path outside this project}"
case "$(realpath -m "$TEST_KEY")" in "$root"/*) echo "Refusing in-tree signing key"; exit 2 ;; esac
case "$(realpath -m "$OUT")" in "$root"|"$root"/*) echo "Use external output folder"; exit 2 ;; esac
(cd "$DEPS" && sha256sum -c "$root/deps.sha256")
umask 077
mkdir -p "$OUT"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/classes" "$tmp/dex"
cp="$DEPS/annotation-1.3.0.jar"
jars=()
for name in aidl api provider shared; do
    jar="$tmp/$name.jar"
    unzip -p "$DEPS/$name-13.1.5.aar" classes.jar > "$jar"
    cp="$cp:$jar"
    jars+=("$jar")
done
javac -encoding UTF-8 -source 8 -target 8 -Xlint:-options \
      -bootclasspath "$ANDROID_JAR:$BT/core-lambda-stubs.jar" \
      -cp "$cp" -d "$tmp/classes" src/*.java
jar cf "$tmp/app.jar" -C "$tmp/classes" .
"$BT/d8" --min-api 24 --lib "$ANDROID_JAR" --classpath "$DEPS/annotation-1.3.0.jar" \
      --output "$tmp/dex" "$tmp/app.jar" "${jars[@]}"
"$BT/aapt2" link -I "$ANDROID_JAR" --manifest AndroidManifest.xml -A assets -o "$tmp/pkg.apk"
(cd "$tmp/dex" && zip -q -0 "$tmp/pkg.apk" classes.dex)
"$BT/zipalign" -f 4 "$tmp/pkg.apk" "$tmp/aligned.apk"
if [[ ! -f "$TEST_KEY" ]]; then
    # Debug-only key; private key kept outside source/artifacts.
    keytool -genkeypair -keystore "$TEST_KEY" -storetype PKCS12 -alias probe \
        -keyalg RSA -keysize 3072 -validity 3650 -dname "CN=HarmonyPlay Probe Debug" \
        -storepass android -keypass android
fi
apk="$OUT/HarmonyPlay-AndroidProbe-0.2.0-debug.apk"
"$BT/apksigner" sign --ks "$TEST_KEY" --ks-key-alias probe --ks-pass pass:android \
    --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
    --v4-signing-enabled false --out "$apk" "$tmp/aligned.apk"
"$BT/zipalign" -c -v 4 "$apk"
"$BT/apksigner" verify --verbose --print-certs "$apk"
"$BT/aapt2" dump badging "$apk"
sha256sum "$apk"
