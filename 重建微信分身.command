#!/bin/bash
# 微信更新后，用新版官方微信重建分身。双击即可运行。
# 不修改原版微信，不碰聊天记录，不强制关闭微信，不需要密码。

SRC="/Applications/WeChat.app"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Wechat.app"
NEW_ID="com.tencent.xinWeChat2"
NEW_NAME="Wechat"
ICON="$(cd "$(dirname "$0")" && pwd)/微信分身图标.icns"
# 官网版由腾讯签名(5A4RE8SF68)，App Store 版由苹果签名(6.1.9)，两种都算官方
OFFICIAL='=anchor apple generic and identifier "com.tencent.xinWeChat" and (certificate leaf[subject.OU] = "5A4RE8SF68" or certificate leaf[field.1.2.840.113635.100.6.1.9] exists)'
STAGE=""

finish() {
  code=$?
  # 只清理本次运行自己新建的临时文件夹
  [ -n "$STAGE" ] && [ -d "$STAGE" ] && rm -rf "$STAGE"
  echo
  [ -t 0 ] && read -r -p "按回车键结束。" _
  exit "$code"
}
trap finish EXIT
trap 'exit 130' INT TERM

stop() { echo; echo "已停止：$1"; exit 1; }
version() { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist" 2>/dev/null || echo "未知"; }
bundle_id() { /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2>/dev/null; }
# /usr/bin/trash 从 macOS 15 才有，这里直接用系统接口，旧系统也能用
move_to_trash() {
  osascript -l JavaScript - "$1" >/dev/null <<'JS'
ObjC.import('Foundation');
function run(argv) {
  const url = $.NSURL.fileURLWithPath(argv[0]);
  if (!$.NSFileManager.defaultManager.trashItemAtURLResultingItemURLError(url, null, null)) throw new Error('trash failed');
}
JS
}
check_closed() {
  pgrep -f "^$1/" >/dev/null
  case $? in
    0) stop "$2 还在运行。请点一下它的窗口，按 Command + Q 退出，再重新运行。" ;;
    1) ;;
    *) stop "无法确认 $2 是否已退出。" ;;
  esac
}

echo "=== 重建微信分身 ==="
[ -d "$SRC" ] || stop "没有找到原版微信 ${SRC}。请先安装微信，并把它放进“应用程序”文件夹。"
[ -f "$ICON" ] || stop "没有找到橙色图标，请把“微信分身图标.icns”和本脚本放在同一个文件夹。"
# Mac 硬盘默认不分大小写：装在 ~/Applications/WeChat.app 的原版微信和分身是同一个路径，不能当成旧分身移走
if [ -e "$DEST" ] && [ "$(bundle_id "$DEST")" != "$NEW_ID" ]; then
  stop "${DEST} 不是本脚本做的分身，可能是原版微信。请先把它移到别处，再重新运行。"
fi
check_closed "$SRC" "原版微信"
check_closed "$DEST" "微信分身"

echo "正在检查原版微信是不是腾讯官方版本……"
codesign --verify --deep --strict -R "$OFFICIAL" "$SRC" || stop "原版微信没有通过官方签名检查，请从官网或 App Store 重新安装。"

echo "原版微信版本：$(version "$SRC")"
if [ -e "$DEST" ]; then
  echo "现有分身版本：$(version "$DEST")"
  echo "旧分身会移到废纸篓，聊天记录不会动。"
  read -r -p "确定重建吗？输入 y 后回车继续，直接回车取消：" answer
else
  read -r -p "还没有分身，现在新建吗？输入 y 后回车继续，直接回车取消：" answer
fi
case "$answer" in y|Y) ;; *) echo "已取消，没有改动任何东西。"; exit 0 ;; esac

# 先在临时文件夹里做好并检查，全部通过后才替换旧分身
mkdir -p "$DEST_DIR" || stop "无法创建文件夹 ${DEST_DIR}。"
STAGE=$(mktemp -d "$DEST_DIR/.wechat2-build.XXXXXX") || stop "无法创建临时文件夹。"
NEW="$STAGE/Wechat.app"

echo "正在复制……"
ditto "$SRC" "$NEW" || stop "复制失败，可能是硬盘空间不足。旧分身没有动。"
echo "正在修改标识……"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $NEW_ID" "$NEW/Contents/Info.plist" || stop "修改标识失败。旧分身没有动。"

echo "正在改名并换成橙色图标……"
PLIST="$NEW/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "$NEW_NAME" "$PLIST" &&
  plutil -replace CFBundleName -string "$NEW_NAME" "$PLIST" || stop "改名失败。旧分身没有动。"
for f in "$NEW"/Contents/Resources/*.lproj/InfoPlist.strings; do
  [ -f "$f" ] || continue
  # 原文件是旧式文本格式，plutil 不能直接修改，先转成二进制格式
  plutil -convert binary1 "$f" &&
    plutil -replace CFBundleDisplayName -string "$NEW_NAME" "$f" &&
    plutil -replace CFBundleName -string "$NEW_NAME" "$f" || stop "改名失败。旧分身没有动。"
done
# 去掉 CFBundleIconName，系统才会使用下面的橙色图标文件
if plutil -extract CFBundleIconName raw "$PLIST" >/dev/null 2>&1; then
  plutil -remove CFBundleIconName "$PLIST" || stop "换图标失败。旧分身没有动。"
fi
plutil -replace CFBundleIconFile -string "AppIcon" "$PLIST" &&
  cp "$ICON" "$NEW/Contents/Resources/AppIcon.icns" || stop "换图标失败。旧分身没有动。"

xattr -cr "$NEW" || stop "清除扩展属性失败。旧分身没有动。"
echo "正在签名……"
codesign --force --deep --sign - "$NEW" || stop "签名失败。旧分身没有动。"

echo "正在检查……"
codesign --verify --deep --strict -R "=identifier \"$NEW_ID\"" "$NEW" || stop "新分身没有通过检查。旧分身没有动。"
codesign --verify --deep --strict -R "$OFFICIAL" "$SRC" || stop "原版微信检查异常。旧分身没有动。"
check_closed "$DEST" "微信分身"

if [ -e "$DEST" ]; then
  move_to_trash "$DEST" || stop "无法把旧分身移到废纸篓。旧分身没有动。"
fi
mv "$NEW" "$DEST" || stop "放置新分身失败。旧分身在废纸篓里，可以右键选“放回原处”。"

echo
echo "完成！新分身版本：$(version "$DEST")"
echo "位置：$DEST"
echo "请自己打开它；如果要求重新登录，用手机扫码即可。"
