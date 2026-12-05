#!/bin/bash
# ═══════════════════════════════════════════════════════════════════
# JPetRemAI v6 — SwiftUI + ShimejiEE 桌面宠物应用
# ═══════════════════════════════════════════════════════════════════
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$SCRIPT_DIR/Sources/JPetRemAI"
OUT="${OUT_DIR:-$SCRIPT_DIR/output}"
ENGINE="$SCRIPT_DIR/engine"
APP_NAME="JPetRemAI"
BUNDLE_ID="com.jpetrem.app.v5"
VERSION="6.2.99"
APP_BUNDLE="$OUT/$APP_NAME.app"

echo "╔══════════════════════════════════════════════════════╗"
echo "║  JPetRemAI v6 — SwiftUI + ShimejiEE 宠物 AI        ║"
echo "╚══════════════════════════════════════════════════════╝"

# ── 1. 环境 ──
if command -v xcodebuild &>/dev/null; then
    SWIFT_SDK=$(xcrun --sdk macosx --show-sdk-path)
    echo "✅ Xcode $(xcodebuild -version 2>&1 | head -1)"
else
    echo "❌ xcodebuild 不可用"; exit 1
fi

# ── 2. 准备目录 ──
# 处理 pip/JDK 安装产生的只读文件权限：先让目录可写，再递归加写权限
find "$OUT" -type d -exec chmod u+w {} \; 2>/dev/null || true
chmod -R u+w "$OUT" 2>/dev/null || true
rm -rf "$OUT"
mkdir -p "$OUT" "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

# ── 2.5 Sparkle 自动更新框架（可选：engine/Sparkle.framework 不存在则跳过）──
SPARKLE_SRC="${SPARKLE_SRC:-$ENGINE/Sparkle.framework}"
SPARKLE_FLAGS=""
if [ -d "$SPARKLE_SRC" ]; then
    mkdir -p "$APP_BUNDLE/Contents/Frameworks"
    cp -R "$SPARKLE_SRC" "$APP_BUNDLE/Contents/Frameworks/"
    SPARKLE_FLAGS="-F$APP_BUNDLE/Contents/Frameworks -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks"
    echo "✅ Sparkle $(defaults read "$SPARKLE_SRC/Resources/Info.plist" CFBundleShortVersionString 2>/dev/null || echo '?')"
else
    echo "⚠️  未找到 Sparkle.framework，跳过自动更新（engine/Sparkle.framework）"
fi

# ── 3. 编译 Swift ──
echo ""
echo ">>> [1] 编译 Swift 源码..."
SWIFT_FILES=$(find "$SRC" -name "*.swift" -type f)
echo "   源文件: $(echo "$SWIFT_FILES" | wc -l | tr -d ' ') 个"

EXECUTABLE="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
swiftc -sdk "$SWIFT_SDK" -target arm64-apple-macos27 \
  -framework SwiftUI -framework AppKit -framework Foundation \
  -framework Combine -framework UserNotifications -framework Carbon \
  $SPARKLE_FLAGS \
  -parse-as-library -o "$EXECUTABLE" $SWIFT_FILES

echo "   ✅ 编译完成: $(du -sh "$EXECUTABLE" | cut -f1)"

# ── 4. Info.plist ──
echo ""
echo ">>> [2] 配置 Info.plist..."
cp "$SRC/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# ── 5. 复制引擎 + 资源 ──
echo ""
echo ">>> [3] 复制资源..."

# ShimejiEE 引擎（engine/ 缺资源时回退到已安装的 App，保证重建后仍可运行）
RES_DIR="$ENGINE"
JRE_DIR="$ENGINE/jre"
INSTALLED="/Users/chenxing/Desktop/JPetRemAI.app/Contents"
if [ ! -f "$RES_DIR/ShimejiEE.jar" ] && [ -f "$INSTALLED/Resources/ShimejiEE.jar" ]; then
    echo "   ⚠️  engine/ 缺少引擎文件，改用已安装的 App 作为资源源"
    RES_DIR="$INSTALLED/Resources"
    JRE_DIR="$INSTALLED/Java"
fi

if [ -d "$RES_DIR" ]; then
    cp "$RES_DIR/ShimejiEE.jar" "$APP_BUNDLE/Contents/Resources/"
    cp "$RES_DIR/flatlaf-3.5.1.jar" "$APP_BUNDLE/Contents/Resources/"
    cp -R "$RES_DIR/lib/" "$APP_BUNDLE/Contents/Resources/lib/" 2>/dev/null
    cp -R "$RES_DIR/conf/" "$APP_BUNDLE/Contents/Resources/conf/" 2>/dev/null
    cp -R "$RES_DIR/img/" "$APP_BUNDLE/Contents/Resources/img/" 2>/dev/null
    echo "   ✅ ShimejiEE 引擎 ($(ls "$RES_DIR/img/" | wc -l | tr -d ' ') 角色)"
fi

# 引擎补丁：新角色从屏幕水平中央的上方落下（Configuration.spawnX 改为居中）
JAVA_SRC="$SCRIPT_DIR/Sources/custom/java"
if [ -f "$JAVA_SRC/com/group_finity/mascot/config/Configuration.java" ]; then
    JAVAC_BIN="${JAVAC_BIN:-$(command -v javac || true)}"
    if [ -n "$JAVAC_BIN" ]; then
        PATCH_OUT=$(mktemp -d)
        if "$JAVAC_BIN" --release 17 -cp "$APP_BUNDLE/Contents/Resources/ShimejiEE.jar" -d "$PATCH_OUT" \
             $(find "$JAVA_SRC" -name "*.java") 2>/dev/null; then
            ( cd "$PATCH_OUT" && "$(dirname "$JAVAC_BIN")/jar" uf \
                "$APP_BUNDLE/Contents/Resources/ShimejiEE.jar" . 2>/dev/null ) && \
                echo "   ✅ 引擎补丁：居中落下 + act 行为命令"
        else
            echo "   ⚠️ 引擎补丁编译失败，使用原版 jar"
        fi
        rm -rf "$PATCH_OUT"
    else
        echo "   ⚠️ 未找到 javac（需 JDK 17），跳过引擎补丁"
    fi
fi

# petdex 新行为名的菜单翻译（Cheer/Shy/Pose → 引擎 ResourceBundle）
PROP_SRC="$SCRIPT_DIR/Sources/custom/properties"
if [ -d "$PROP_SRC" ] && [ -f "$APP_BUNDLE/Contents/Resources/ShimejiEE.jar" ]; then
    JAR_BIN="/usr/bin/jar"
    [ -x "$JAR_BIN" ] || JAR_BIN="$(command -v jar || true)"
    if [ -n "$JAR_BIN" ] && [ -x "$JAR_BIN" ]; then
        ( cd "$PROP_SRC" && "$JAR_BIN" uf "$APP_BUNDLE/Contents/Resources/ShimejiEE.jar" \
            behaviornames.properties behaviornames_zh_TW.properties \
            behaviornames_zh_CN.properties behaviornames_ja.properties 2>/dev/null ) \
            && echo "   ✅ 行为名翻译注入（Cheer/Shy/Pose）" || echo "   ⚠️ 翻译注入失败（不影响运行）"
    fi
fi

# JRE
if [ -d "$JRE_DIR" ]; then
    rm -rf "$APP_BUNDLE/Contents/Java" 2>/dev/null
    cp -R "$JRE_DIR/" "$APP_BUNDLE/Contents/Java/"
    echo "   ✅ JRE"
fi

# StartupLoader
if [ -f "$RES_DIR/StartupLoader.class" ]; then
    cp "$RES_DIR/StartupLoader.class" "$APP_BUNDLE/Contents/Resources/" && echo "   ✅ StartupLoader"
elif [ -x "$APP_BUNDLE/Contents/Java/Home/bin/javac" ] && [ -f "$SCRIPT_DIR/Sources/custom/StartupLoader.java" ]; then
    CP="$APP_BUNDLE/Contents/Resources/ShimejiEE.jar"
    TMPD=$(mktemp -d)
    "$APP_BUNDLE/Contents/Java/Home/bin/javac" -cp "$CP" "$SCRIPT_DIR/Sources/custom/StartupLoader.java" -d "$TMPD" 2>/dev/null && \
      mv "$TMPD/StartupLoader.class" "$APP_BUNDLE/Contents/Resources/" && \
      echo "   ✅ StartupLoader (编译)"
    rm -rf "$TMPD"
fi
# 头像 + 图标
if [ -f "$SRC/Resources/avatar.jpg" ]; then
    cp "$SRC/Resources/avatar.jpg" "$APP_BUNDLE/Contents/Resources/" && echo "   ✅ avatar.jpg"
fi
# 收款码
if [ -f "$SRC/Resources/qrcode_author.png" ]; then
    cp "$SRC/Resources/qrcode_author.png" "$APP_BUNDLE/Contents/Resources/" && echo "   ✅ QR Code"
fi

# I18N 多语言文件
if [ -f "$SRC/Resources/I18N.json" ]; then
    cp "$SRC/Resources/I18N.json" "$APP_BUNDLE/Contents/Resources/" && echo "   ✅ I18N.json"
fi

if [ -f "$SRC/Resources/appicon.icns" ]; then
    cp "$SRC/Resources/appicon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns" && echo "   ✅ appicon.icns"
fi



# ── 6. 权限 ──
echo ""
echo ">>> [4] 权限修复..."
chmod -R a+rX "$APP_BUNDLE"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
find "$APP_BUNDLE/Contents/Java/Home/bin" -type f -exec chmod +x {} \; 2>/dev/null || true
find "$APP_BUNDLE/Contents/Resources" -name "*.dylib" -exec chmod +x {} \; 2>/dev/null || true
echo "   ✅ 完成"

# ── 7. 签名 ──
echo ""
echo ">>> [5] 代码签名..."
DEV_ID=$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" | head -1 | sed 's/.*"\(.*\)"/\1/' || true)
SIGN_ID=${DEV_ID:-"-"}
# Sparkle 内部有嵌套的 app / XPC 服务，必须先深签框架，否则整体签名会失败
if [ -d "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework" ]; then
    codesign -f --deep -s "$SIGN_ID" "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework" 2>/dev/null || true
fi
codesign -f -s "$SIGN_ID" --timestamp "$APP_BUNDLE" 2>/dev/null && \
  echo "   ✅ 签名完成" || echo "   ⚠️ ad-hoc 签名"

# ── 8. PKG ──
echo ""
echo ">>> [6] 创建 PKG..."
PKG_STAGING="$OUT/pkg_staging"; mkdir -p "$PKG_STAGING"
cp -R "$APP_BUNDLE" "$PKG_STAGING/"
cat > "$OUT/postinstall" << 'PI'
#!/bin/bash
APP="/Applications/JPetRemAI.app"
xattr -rd com.apple.quarantine "$APP" 2>/dev/null || true
chmod +x "$APP/Contents/MacOS/JPetRemAI" 2>/dev/null || true
find "$APP/Contents/Java" -type f -exec chmod +x {} \; 2>/dev/null || true
find "$APP/Contents/Resources" -name "*.dylib" -exec chmod +x {} \; 2>/dev/null || true
echo "✅ JPetRemAI v6 安装完成"
PI
chmod +x "$OUT/postinstall"
pkgbuild --root "$PKG_STAGING" --scripts "$OUT" --identifier "$BUNDLE_ID" \
  --version "$VERSION" --install-location "/Applications" "$OUT/$APP_NAME.pkg" 2>&1
rm -rf "$PKG_STAGING" "$OUT/postinstall"
echo "   ✅ PKG: $(du -sh "$OUT/$APP_NAME.pkg" | cut -f1)"

# ── 9. DMG ──
echo ""
echo ">>> [7] 创建 DMG..."
DMG_STAGING="$OUT/dmg_staging"; mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -sf /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGING" \
  -ov -format UDZO "$OUT/$APP_NAME.dmg" 2>&1
rm -rf "$DMG_STAGING"
echo "   ✅ DMG: $(du -sh "$OUT/$APP_NAME.dmg" | cut -f1)"

echo ""
echo "╔══════════════════════════════════════════════════════╗"
echo "║  ✅ 构建完成 (v$VERSION)                          ║"
echo "╚══════════════════════════════════════════════════════╝"
echo ""
echo "📦 输出:"
ls -lh "$OUT"/*.dmg "$OUT"/*.pkg 2>/dev/null || true
echo ""
echo "📱 App: $APP_BUNDLE ($(du -sh "$APP_BUNDLE" | cut -f1))"
