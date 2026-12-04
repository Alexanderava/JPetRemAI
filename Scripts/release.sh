#!/bin/bash
# ═══════════════════════════════════════════════════════════════════
# JPetRemAI 发布脚本 —— 出包 → 签名 → 传 GitHub Release → 更新 appcast.xml
#
#   ./Scripts/release.sh                 # 用 build.sh 里的 VERSION
#   ./Scripts/release.sh 6.1.1           # 指定版本
#
# 依赖：
#   - engine/sparkle/bin/sign_update（Sparkle 发行包里的工具）
#   - 私钥在登录钥匙串（generate_keys 生成时写入，或 SIGN_KEY_FILE 指定文件）
#   - gh 已登录（上传 Release、推送 appcast）
# ═══════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_SLUG="Alexanderava/JPetRemAI"
RAW_BASE="https://github.com/$REPO_SLUG/releases/latest/download"
DL_BASE="https://github.com/$REPO_SLUG/releases/download"

cd "$REPO_DIR"

VERSION="${1:-$(grep -E '^VERSION=' build.sh | head -1 | sed 's/.*="\(.*\)"/\1/')}"
BUILD="${BUILD:-$(grep -A1 'CFBundleVersion' Sources/JPetRemAI/Info.plist | tail -1 | sed 's/[^0-9]//g')}"
TAG="v$VERSION"
BUILD_DIR="${BUILD_DIR:-/tmp/jpet-release}"
APP="$BUILD_DIR/JPetRemAI.app"
ZIP="$BUILD_DIR/JPetRemAI-$VERSION.zip"

SIGN_TOOL="$REPO_DIR/engine/sparkle/bin/sign_update"
[ -x "$SIGN_TOOL" ] || SIGN_TOOL="$(command -v sign_update || true)"
[ -x "$SIGN_TOOL" ] || { echo "❌ 找不到 sign_update（放到 engine/sparkle/bin/ 或装进 PATH）"; exit 1; }

echo "▶ 版本 $VERSION (build $BUILD) → $TAG"

# ── 1. 构建（输出到临时目录，避免动仓库里的 output/）──
OUT_DIR="$BUILD_DIR" ./build.sh
[ -d "$APP" ] || { echo "❌ 构建产物缺失：$APP"; exit 1; }

# ── 2. 打 zip（Sparkle 只吃 zip，且必须保留 .app 结构）──
mkdir -p "$BUILD_DIR"; rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
SIZE=$(stat -f%z "$ZIP")
echo "▶ zip: $ZIP ($(du -h "$ZIP" | cut -f1))"

# ── 3. EdDSA 签名 ──
if [ -n "${SIGN_KEY_FILE:-}" ]; then
    SIGLINE=$("$SIGN_TOOL" --ed-key-file "$SIGN_KEY_FILE" "$ZIP")
else
    SIGLINE=$("$SIGN_TOOL" "$ZIP")
fi
ED_SIG=$(echo "$SIGLINE" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
[ -n "$ED_SIG" ] || { echo "❌ 签名失败：$SIGLINE"; exit 1; }
echo "▶ 签名: ${ED_SIG:0:24}…"

# ── 4. 上传 Release ──
URL="$DL_BASE/$TAG/$(basename "$ZIP")"
gh release view "$TAG" -R "$REPO_SLUG" >/dev/null 2>&1 \
    && gh release upload "$TAG" "$ZIP" -R "$REPO_SLUG" --clobber \
    || gh release create "$TAG" "$ZIP" -R "$REPO_SLUG" \
         --title "JPetRemAI $VERSION" --notes "JPetRemAI $VERSION (build $BUILD)"
echo "▶ Release: $URL"

# ── 5. 写 appcast.xml ──
cd "$REPO_DIR"
[ -f appcast.xml ] || cat > appcast.xml <<'HEAD'
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>JPetRemAI</title>
    <link>https://github.com/Alexanderava/JPetRemAI</link>
    <description>JPetRemAI desktop pet updates</description>
    <language>en</language>
  </channel>
</rss>
HEAD

python3 - "$VERSION" "$BUILD" "$URL" "$SIZE" "$ED_SIG" <<'PY'
import sys, re, datetime, pathlib
version, build, url, size, sig = sys.argv[1:6]
p = pathlib.Path("appcast.xml")
xml = p.read_text(encoding="utf-8")
# 已有同版本条目就整条替换
xml = re.sub(r"\s*<item>(?:(?!</item>).)*?<sparkle:version>%s</sparkle:version>.*?</item>" % re.escape(build),
             "", xml, flags=re.S)
now = datetime.datetime.now(datetime.timezone.utc).strftime("%a, %d %b %Y %H:%M:%S +0000")
item = f"""    <item>
      <title>Version {version}</title>
      <pubDate>{now}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<h3>JPetRemAI {version}</h3><p>見 <a href="https://github.com/Alexanderava/JPetRemAI/releases/tag/v{version}">release notes</a>。</p>]]></description>
      <enclosure url="{url}" length="{size}" type="application/octet-stream" sparkle:edSignature="{sig}" />
    </item>
"""
xml = xml.replace("  </channel>", item + "  </channel>")
p.write_text(xml, encoding="utf-8")
print("▶ appcast.xml 已更新")
PY

# ── 5.5 把 appcast.xml 挂到 Release 上（Sparkle 的 SUFeedURL 指向它）──
gh release upload "$TAG" appcast.xml -R "$REPO_SLUG" --clobber
echo "▶ appcast 已上传为 Release 附件"

# ── 6. 推送 ──
git add appcast.xml
git -c user.name="Alexanderava" -c user.email="xingrem@icloud.com" \
    commit -q -m "chore(update): appcast $VERSION (build $BUILD)" || true
git push origin main
curl -sL -m 20 "https://purge.jsdelivr.net/gh/$REPO_SLUG@main/appcast.xml" >/dev/null 2>&1 || true
echo "✅ 完成：$RAW_BASE/appcast.xml"
