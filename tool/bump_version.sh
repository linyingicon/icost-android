#!/usr/bin/env bash
# 版本号递增：三段式 X.Y.Z，每段均为单个数字 0-9
#   - 末位 Z +1；Z 到 9 后再 +1 则 Z 归 0、Y +1
#   - Y 满 10 则 Y 归 0、X +1（X 不设上限）
#   - versionCode（构建号）每次固定 +1
# 用法：
#   bash tool/bump_version.sh          # 按上面的进位规则自动递增
#   bash tool/bump_version.sh 1.2.5    # 直接指定 versionName（versionCode 仍 +1）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PUBSPEC="$ROOT/pubspec.yaml"
LOCALPROP="$ROOT/android/local.properties"

# 读取当前版本，形如 1.2.5+148
CURRENT="$(grep -E '^version:' "$PUBSPEC" | awk '{print $2}' | tr -d '\r')"
NAME="${CURRENT%%+*}"
CODE="${CURRENT##*+}"

if [ -z "$NAME" ] || [ -z "$CODE" ]; then
  echo "无法解析版本号：$CURRENT" >&2
  exit 1
fi

if [ $# -ge 1 ]; then
  NEW_NAME="$1"
else
  IFS='.' read -r MAJOR MINOR PATCH <<< "$NAME"
  # 用 10# 强制十进制，避免 08/09 被当成八进制解析
  PATCH=$((10#$PATCH + 1))
  if [ "$PATCH" -ge 10 ]; then
    PATCH=0
    MINOR=$((10#$MINOR + 1))
    if [ "$MINOR" -ge 10 ]; then
      MINOR=0
      MAJOR=$((10#$MAJOR + 1))
    fi
  fi
  NEW_NAME="${MAJOR}.${MINOR}.${PATCH}"
fi
NEW_CODE=$((10#$CODE + 1))

# 写回 pubspec.yaml
sed -i.bak -E "s/^version:.*/version: ${NEW_NAME}+${NEW_CODE}/" "$PUBSPEC"
rm -f "$PUBSPEC.bak"

# 写回 android/local.properties（若存在对应字段）
if [ -f "$LOCALPROP" ]; then
  sed -i.bak -E "s/^flutter.versionName=.*/flutter.versionName=${NEW_NAME}/" "$LOCALPROP"
  sed -i.bak -E "s/^flutter.versionCode=.*/flutter.versionCode=${NEW_CODE}/" "$LOCALPROP"
  rm -f "$LOCALPROP.bak"
fi

echo "版本已更新：${CURRENT} -> ${NEW_NAME}+${NEW_CODE}"
echo "  versionName = ${NEW_NAME}"
echo "  versionCode = ${NEW_CODE}"
