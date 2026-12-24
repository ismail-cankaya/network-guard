#!/bin/sh
# Yayın dosyalarını dist/ içine derler: netguard.exe, network-guard.apk, network-guard-app.zip, SHA256SUMS.
# Aynı kaynak ve aynı Go sürümü her bilgisayarda aynı netguard.exe'yi verir (ADR-0022).
# APK için android/key.properties, Windows uygulaması (zip) için Windows gerekir; olmayan atlanır.
set -eu
cd "$(dirname "$0")/.."
version=$(cat VERSION)
grep -qx "version: $version" packages/netguard_ui/pubspec.yaml || { echo "netguard_ui sürümü $version değil" >&2; exit 1; }
grep -qx "version: $version" app/pubspec.yaml || { echo "app sürümü $version değil" >&2; exit 1; }
want=$(sed -n 's/^go //p' go.mod)
export GOTOOLCHAIN="go$want"
rm -f dist/netguard.exe dist/network-guard.apk dist/network-guard-app.zip dist/SHA256SUMS
mkdir -p dist
GOFLAGS= GOEXPERIMENT= GOOS=windows GOARCH=amd64 GOAMD64=v1 CGO_ENABLED=0 \
	go build -trimpath -buildvcs=false -ldflags "-s -w -buildid= -X main.version=$version" -o dist/netguard.exe ./cmd/netguard
files=netguard.exe
if [ -f android/key.properties ]; then
	(cd app && flutter pub get)
	(cd android && "${GRADLE:-gradle}" -q :app:assembleRelease)
	cp android/app/build/outputs/apk/release/app-release.apk dist/network-guard.apk
	files="$files network-guard.apk"
else
	echo "android/key.properties yok: APK derlenmedi" >&2
fi
case "$(uname -s)" in
MINGW* | MSYS*)
	(cd app && flutter build windows --release)
	out=app/build/windows/x64/runner/Release
	cp dist/netguard.exe "$out/"
	powershell.exe -NoProfile -Command "Compress-Archive -Path '$out/*' -DestinationPath dist/network-guard-app.zip"
	files="$files network-guard-app.zip"
	;;
*) echo "Windows uygulaması yalnız Windows'ta derlenir" >&2 ;;
esac
# shellcheck disable=SC2086
(cd dist && sha256sum $files | tee SHA256SUMS)
