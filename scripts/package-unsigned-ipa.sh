#!/bin/sh
# Собирает неподписанный .ipa из Pinator.app: zip с каталогом Payload/.
# Так iloader, AltStore и SideStore могут подписать приложение своим Apple ID.
set -eu

if [ "$#" -ne 2 ]; then
  echo "usage: package-unsigned-ipa.sh DERIVED_DATA_PATH OUTPUT.ipa" >&2
  exit 2
fi

DERIVED=$1
OUT=$2

APP=$(find "$DERIVED" -type d -name 'Pinator.app' | grep iphoneos | head -n 1 || true)
if [ -z "$APP" ]; then
  echo "Не найден Pinator.app для iphoneos в $DERIVED" >&2
  find "$DERIVED" -name 'Pinator.app' -print >&2 || true
  exit 1
fi

if [ ! -f "$APP/Pinator" ]; then
  echo "В $APP нет исполняемого файла" >&2
  exit 1
fi

case "$OUT" in
  /*) ;;
  *) OUT="$PWD/$OUT" ;;
esac
mkdir -p "$(dirname "$OUT")"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
mkdir -p "$WORKDIR/Payload"
cp -R "$APP" "$WORKDIR/Payload/Pinator.app"
rm -rf "$WORKDIR/Payload/Pinator.app/_CodeSignature"
rm -f "$WORKDIR/Payload/Pinator.app/embedded.mobileprovision"

rm -f "$OUT"
(
  cd "$WORKDIR"
  zip -r -y -q "$OUT" Payload
)

unzip -l "$OUT" | grep -q 'Payload/Pinator.app/Info.plist'
echo "Готово: $OUT"
