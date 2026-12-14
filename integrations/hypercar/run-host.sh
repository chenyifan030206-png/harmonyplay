#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
review="$(cd "$(dirname "$0")" && pwd)"
upstream="$(cd "$1" && pwd)"
deps="$(cd "$2" && pwd)"
out="$3"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
(
  cd "$upstream"
  test "$(git rev-parse HEAD)" = "dab26c9dc12ae57f9f6422b5421d6aab0d9615bc"
  git apply --check --reverse "$review/hypercar-dab26c9-single-install.patch"
)
cd "$upstream"
classes="$out/classes"
mkdir -p "$classes"
base=app/src/main/java/io/github/hypercar
tests=app/src/test/java/io/github/hypercar
java com.sun.tools.javac.Main -source 17 -target 17 -d "$classes" \
  "$base/core/EncodedPicturePacket.java" "$review/EncodedPicturePacketHostTest.java"
java -Xms128m -Xmx384m -cp "$classes" io.github.hypercar.core.EncodedPicturePacketHostTest | tee "$out/host-media.txt"
cat > "$out/StartupRequirementConstants.kt" <<'EOF'
package io.github.hypercar.session
internal object StartupRequirements { const val CARWITH_PACKAGE = "com.miui.carlink" }
EOF
cp="$classes:$deps/android-all-15-robolectric-12650502.jar:$deps/kotlin-stdlib-2.0.21.jar:$deps/kotlinx-coroutines-core-jvm-1.6.4.jar:$deps/junit-4.13.2.jar:$deps/hamcrest-core-1.3.jar:$deps/annotations-13.0.jar"
java -Xmx1300m -cp "$deps/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect \
  -jvm-target 17 -classpath "$cp" -d "$classes" \
  "$base"/core/{CarWithHevcTranscoder,CodecSurfaceBridge,MapProjectionStatistics,MapCompositeCadence}.kt \
  "$base"/settings/{VideoHardwareCapabilities,VideoEncodingPlan,VideoCodecPolicy,VideoPerformance}.kt \
  "$base"/session/{StartupReadiness,CarWithSourceProvider}.kt "$out/StartupRequirementConstants.kt" \
  "$tests"/session/StartupReadinessTest.kt "$tests"/core/{TranscodeComponentTest,MapCompositeCadenceTest}.kt \
  "$review/ReceiverGeometryHost.kt"
java -cp "$cp" org.junit.runner.JUnitCore io.github.hypercar.session.StartupReadinessTest \
  io.github.hypercar.core.TranscodeComponentTest io.github.hypercar.core.MapCompositeCadenceTest \
  | tee "$out/host-source.txt"
java -cp "$cp" io.github.hypercar.core.ReceiverGeometryHostKt > "$out/receiver-geometry.csv"
python3 "$review/simulate-receiver.py" "$out/receiver-geometry.csv" "$out" | tee "$out/host-receiver.txt"
