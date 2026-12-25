#!/bin/bash
# Пробна збірка AnyPlay для iPhone та iPad на Mac через Xcode, коли на GitHub немає вільної машини. Без випуску й підпису;
# на пристрої нічого не ставить. Кроки ті самі, що в .github/workflows/anyplay-ios.yml.
# Готова рідна частина (AnyPlayCore.xcframework) береться з артефакту AnyPlay-iOS будь-якої збірки, після якої не мінялись
# lib/, ios/core/, cmake/ і third-party/.
# Запуск: bash build-on-mac.sh /шлях/AnyPlay-iOS.zip гілка
set -eo pipefail
ZIP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
W="$(mktemp -d)"; cd "$W"; echo "Робоча тека: $W"
git clone -q --depth 1 -b "${2:-anyplay}" https://github.com/yuraburesh/chiaki-ng src
echo "Комміт: $(git -C src rev-parse --short HEAD)"
mkdir pack && unzip -q "$ZIP" -d pack
curl -fsSL -o xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip && unzip -q xcodegen.zip
cd src
BUILD="$(tr -d '[:space:]' < anyplay-build.txt)"
mkdir -p ios/App/Frameworks ios/App/Resources
cp -R "$W/pack/Frameworks/AnyPlayCore.xcframework" ios/App/Frameworks/
cp -R android/app/src/main/assets/anyplay ios/App/Resources/web
cp android/app/src/main/assets/cacert.pem ios/App/Resources/cacert.pem
mkdir -p ios/App/Resources/web/keys
cp gui/res/anyplay-controls*.json ios/App/Resources/web/keys/
cp gui/include/anyplayvehicle.h ios/App/AnyPlay/anyplayvehicle.h
sed -i '' "s/ANYPLAY_BUILD: \"1\"/ANYPLAY_BUILD: \"$BUILD\"/; s/MARKETING_VERSION: \"1.0\"/MARKETING_VERSION: \"1.0.$BUILD\"/; s/CURRENT_PROJECT_VERSION: \"1\"/CURRENT_PROJECT_VERSION: \"$BUILD\"/" ios/App/project.yml
cd ios/App && "$W/xcodegen/bin/xcodegen" generate
xcodebuild -project AnyPlay.xcodeproj -scheme AnyPlay -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$W/dd" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build > "$W/build.log" 2>&1 \
  || { grep -E "error:" "$W/build.log" | sort -u | head -40; echo "Повний журнал: $W/build.log"; exit 1; }
mkdir -p "$W/ipa/Payload" && cp -R "$W/dd/Build/Products/Release-iphoneos/AnyPlay.app" "$W/ipa/Payload/"
(cd "$W/ipa" && zip -qry "$W/AnyPlay-iPhone-$BUILD.ipa" Payload)
echo "ГОТОВО: $W/AnyPlay-iPhone-$BUILD.ipa"; shasum -a 256 "$W/AnyPlay-iPhone-$BUILD.ipa"
