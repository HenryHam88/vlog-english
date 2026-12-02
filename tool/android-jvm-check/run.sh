#!/bin/bash
# Compiles PcmConvert.kt with the Kotlin compiler shipped in the Gradle distribution and runs the JVM check.
set -e
source /home/box/sdk/env.sh
G=$(ls -d /home/box/.gradle/wrapper/dists/gradle-*/*/gradle-*/lib | head -1)
CP="$G/kotlin-compiler-embeddable-2.3.20.jar:$G/kotlin-stdlib-2.3.20.jar:$G/kotlin-script-runtime-2.3.20.jar:$G/kotlin-reflect-2.3.20.jar:$G/kotlin-daemon-embeddable-2.3.20.jar:$G/kotlinx-coroutines-core-jvm-1.10.2.jar:$(find /home/box/.gradle/caches -name 'trove4j-1.0.20200330.jar' | head -1):$(find /home/box/.gradle/caches -name 'annotations-13.0.jar' | head -1)"
D=$(dirname "$0"); OUT=/tmp/pcmcheck; rm -rf $OUT; mkdir -p $OUT
java -cp "$CP" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -cp "$G/kotlin-stdlib-2.3.20.jar" -d $OUT \
  "$D/../../android/app/src/main/kotlin/io/github/henryham88/vlog_english/PcmConvert.kt" "$D/PcmConvertCheck.kt" 2>&1 | grep -v "^warning" || true
java -cp "$OUT:$G/kotlin-stdlib-2.3.20.jar" PcmConvertCheckKt
