#!/bin/bash
# 在临时主目录里跑真实脚本，不碰正在用的分身。
# 需要：/Applications/WeChat.app 已安装且没有在运行，约 2 GB 空闲空间。
cd "$(dirname "$0")/.." || exit 1
SCRIPT="$PWD/重建微信分身.command"
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
MARK="test-$(basename "$T")"
pass=0; fail=0; store=""; other=""
ok() { if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "通过  $1"; else fail=$((fail+1)); echo "失败  $1（期望 $2，实际 $3）"; fi; }
id_of() { /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2>/dev/null; }
fake_app() { mkdir -p "$1/Contents" && plutil -create xml1 "$1/Contents/Info.plist" && plutil -insert CFBundleIdentifier -string "$2" "$1/Contents/Info.plist"; }
run() { env HOME="$1" bash "$SCRIPT" <<<"$2" >"$T/log" 2>&1; }

# 1. 官方签名规则：官网版和 App Store 版都放行，别家签名和改过的包都拒绝
RULE=$(sed -n "s/^OFFICIAL='\(.*\)'$/\1/p" "$SCRIPT")
codesign --verify -R "$RULE" /Applications/WeChat.app 2>/dev/null; ok "本机的原版微信算官方" 0 $?
for a in /Applications/*.app; do
  auth=$(codesign -dvv "$a" 2>&1 | grep -m1 '^Authority=')
  case "$auth" in
    *"Apple Mac OS Application Signing"*) store=${store:-$a} ;;
    *5A4RE8SF68*) ;;
    *"Developer ID Application"*) other=${other:-$a} ;;
  esac
  [ -n "$store" ] && [ -n "$other" ] && break
done
# 把规则里的标识换成 $1 的标识，再拿去检查 $1，只考验签名者这一条
check_signer() { codesign --verify -R "${RULE/com.tencent.xinWeChat/$(id_of "$1")}" "$1" 2>/dev/null; }
if [ -n "$store" ]; then check_signer "$store"; ok "App Store 签名算官方（用 ${store##*/} 代替）" 0 $?; else echo "跳过  本机没有 App Store 应用"; fi
if [ -n "$other" ]; then check_signer "$other"; ok "别家开发者的签名被拒绝（${other##*/}）" 3 $?; else echo "跳过  本机没有别家开发者的应用"; fi

# 2. 原版微信装在 ~/Applications 时，和分身同路径，绝不能移走它
H="$T/h1"; fake_app "$H/Applications/WeChat.app" com.tencent.xinWeChat
run "$H" y; ok "同路径的原版微信：脚本停下" 1 $?
ok "同路径的原版微信：还在原地" com.tencent.xinWeChat "$(id_of "$H/Applications/WeChat.app")"

if pgrep -f '^/Applications/WeChat.app/' >/dev/null; then
  echo "跳过  原版微信在运行，没有测试重建"; fail=$((fail+1))
else
  # 3. 直接回车等于取消
  H="$T/h2"; OLD="$H/Applications/Wechat.app"; fake_app "$OLD" com.tencent.xinWeChat2; touch "$OLD/$MARK"
  run "$H" ""; ok "直接回车：正常退出" 0 $?
  [ -e "$OLD/$MARK" ]; ok "直接回车：旧分身没动" 0 $?

  # 4. 完整重建
  run "$H" y; code=$?; ok "重建：成功" 0 $code
  [ "$code" -eq 0 ] || tail -5 "$T/log"
  ok "重建：标识" com.tencent.xinWeChat2 "$(id_of "$OLD")"
  ok "重建：版本和原版一致" "$(plutil -extract CFBundleVersion raw /Applications/WeChat.app/Contents/Info.plist)" "$(plutil -extract CFBundleVersion raw "$OLD/Contents/Info.plist")"
  cmp -s 微信分身图标.icns "$OLD/Contents/Resources/AppIcon.icns"; ok "重建：橙色图标" 0 $?
  codesign --verify --deep --strict "$OLD" 2>/dev/null; ok "重建：签名完整" 0 $?
  codesign --verify -R "$RULE" "$OLD" 2>/dev/null; ok "重建：分身不会被当成官方微信" 3 $?
  # 系统接口总是用真正的废纸篓；按唯一标记找到测试用的假分身，核对后只删它
  if ls ~/.Trash >/dev/null 2>&1; then
    trashed=""
    for d in ~/.Trash/Wechat*.app; do [ -e "$d/$MARK" ] && trashed=$d; done
    [ -n "$trashed" ]; ok "重建：旧分身在废纸篓" 0 $?
    [ -n "$trashed" ] && rm -rf "$trashed"
  else
    echo "跳过  没有权限查看废纸篓；里面会多一个几 KB 的 Wechat.app，可以删掉"
  fi
  ok "重建：没有留下临时文件夹" "" "$(find "$H/Applications" -maxdepth 1 -name '.wechat2-build.*')"
fi
echo; echo "$pass 通过，$fail 失败"; [ "$fail" -eq 0 ]
