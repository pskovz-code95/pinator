#!/bin/sh
# Проверяет, что проект можно переподписать бесплатным Apple ID:
# нет платных entitlements и неподписанная сборка описана в GitHub Actions.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
fail=0

if find "$ROOT/ios" -name '*.entitlements' | grep -q .; then
  echo "Найден файл .entitlements. Для iloader он не нужен и может помешать бесплатной подписи."
  fail=1
fi

if grep -R -n -E 'aps-environment|com\.apple\.developer\.icloud|com\.apple\.security\.application-groups|associated-domains|remote-notification' \
  "$ROOT/ios" \
  --include='*.plist' --include='*.entitlements' --include='*.pbxproj' --include='*.swift' --include='*.xcconfig'
then
  echo "В проекте есть возможность, для которой нужен платный аккаунт Apple."
  fail=1
fi

if ! grep -q '<key>ITSAppUsesNonExemptEncryption</key>' "$ROOT/ios/Pinator/Info.plist"; then
  echo "В Info.plist нет ITSAppUsesNonExemptEncryption."
  fail=1
fi

# iloader и Apple берут имя App ID из Info.plist и отвергают кириллицу.
# Русское имя под иконкой задаётся в ru.lproj/InfoPlist.strings.
if grep -A1 -E '<key>CFBundle(Display)?Name</key>' "$ROOT/ios/Pinator/Info.plist" \
  | grep -v '<key>' | LC_ALL=C grep -q '[^ -~[:space:]]'
then
  echo "В Info.plist имя приложения не латиницей. Для бесплатной подписи нужна латиница."
  fail=1
fi

if ! grep -q 'CODE_SIGNING_ALLOWED=NO' "$ROOT/.github/workflows/ios-unsigned.yml"; then
  echo "В ios-unsigned.yml нет CODE_SIGNING_ALLOWED=NO."
  fail=1
fi

if ! grep -q 'upload-artifact' "$ROOT/.github/workflows/ios-unsigned.yml"; then
  echo "В ios-unsigned.yml нет выгрузки артефакта."
  fail=1
fi

if ! grep -q 'action-gh-release' "$ROOT/.github/workflows/ios-unsigned.yml"; then
  echo "В ios-unsigned.yml нет публикации GitHub Release."
  fail=1
fi

if ! grep -q 'SUPPORT_EXTERNAL_LINKS=YES' "$ROOT/.github/workflows/ios-unsigned.yml"; then
  echo "Неподписанная сборка должна включать способы поддержки: SUPPORT_EXTERNAL_LINKS=YES."
  fail=1
fi

if ! grep -q 'SUPPORT_EXTERNAL_LINKS = NO' "$ROOT/.github/workflows/ios-testflight.yml"; then
  echo "Сборка TestFlight должна скрывать внешние способы: SUPPORT_EXTERNAL_LINKS = NO."
  fail=1
fi

if ! grep -q 'SUPPORT_EXTERNAL_LINKS = NO' "$ROOT/codemagic.yaml"; then
  echo "Codemagic TestFlight должен ставить SUPPORT_EXTERNAL_LINKS = NO."
  fail=1
fi

if ! grep -q 'Payload' "$ROOT/scripts/package-unsigned-ipa.sh"; then
  echo "Скрипт упаковки IPA не кладёт приложение в Payload/."
  fail=1
fi

for file in "$ROOT"/ios/Pinator/*.swift "$ROOT"/ios/PinatorTests/*.swift; do
  base=$(basename "$file")
  if ! grep -q "$base" "$ROOT/ios/Pinator.xcodeproj/project.pbxproj"; then
    echo "Файл $base не входит в Xcode-проект."
    fail=1
  fi
done

scheme="$ROOT/ios/Pinator.xcodeproj/xcshareddata/xcschemes/Pinator.xcscheme"
if [ ! -f "$scheme" ]; then
  echo "Нет общей схемы Pinator."
  fail=1
else
  ids=$(sed -n 's/.*BlueprintIdentifier = "\([A-F0-9]*\)".*/\1/p' "$scheme")
  for id in $ids; do
    if ! grep -q "$id" "$ROOT/ios/Pinator.xcodeproj/project.pbxproj"; then
      echo "Схема ссылается на неизвестный target $id"
      fail=1
    fi
  done
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi

echo "Проект готов к переподписи бесплатным Apple ID."
