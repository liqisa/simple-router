#!/bin/bash

# SimpleRouter Xcode 项目创建脚本
# 这个脚本会创建一个简化版的 Xcode 项目用于 UI 测试（不包含 Network Extension）

set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
XCODE_PROJECT_DIR="$PROJECT_DIR/SimpleRouterApp"

echo "🚀 SimpleRouter Xcode 项目创建脚本"
echo "=================================="
echo ""

# 检查是否已安装 Xcode
if ! command -v xcodebuild &> /dev/null; then
    echo "❌ 错误: 未检测到 Xcode，请先安装 Xcode"
    exit 1
fi

echo "✅ 检测到 Xcode: $(xcodebuild -version | head -n 1)"
echo ""

# 创建项目目录
if [ -d "$XCODE_PROJECT_DIR" ]; then
    echo "⚠️  目录 $XCODE_PROJECT_DIR 已存在"
    read -p "是否删除并重新创建? (y/n): " -n 1 -r
    echo ""
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf "$XCODE_PROJECT_DIR"
    else
        echo "取消操作"
        exit 0
    fi
fi

mkdir -p "$XCODE_PROJECT_DIR"
cd "$XCODE_PROJECT_DIR"

echo "📁 创建项目结构..."

# 创建目录结构
mkdir -p SimpleRouter/App
mkdir -p SimpleRouter/Views/Dashboard
mkdir -p SimpleRouter/Views/Traffic
mkdir -p SimpleRouter/Views/Rules
mkdir -p SimpleRouter/Views/Server
mkdir -p SimpleRouter/Views/Settings
mkdir -p SimpleRouter/ViewModels
mkdir -p Shared/Models
mkdir -p Shared/Storage
mkdir -p Shared/Utils
mkdir -p Shared/Mock
mkdir -p Shared/Resources

# 复制源代码文件
echo "📋 复制源代码..."

# 复制 Shared 代码
cp "$PROJECT_DIR/SimpleRouter/Shared/Models/"*.swift Shared/Models/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/Shared/Storage/"*.swift Shared/Storage/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/Shared/Utils/"*.swift Shared/Utils/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/Shared/Mock/"*.swift Shared/Mock/ 2>/dev/null || true

# 复制资源文件
cp "$PROJECT_DIR/SimpleRouter/Shared/Resources/"*.json Shared/Resources/ 2>/dev/null || true

# 复制 App 代码
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/App/"*.swift SimpleRouter/App/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/Views/"*.swift SimpleRouter/Views/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/Views/Dashboard/"*.swift SimpleRouter/Views/Dashboard/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/Views/Traffic/"*.swift SimpleRouter/Views/Traffic/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/Views/Rules/"*.swift SimpleRouter/Views/Rules/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/Views/Server/"*.swift SimpleRouter/Views/Server/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/Views/Settings/"*.swift SimpleRouter/Views/Settings/ 2>/dev/null || true
cp "$PROJECT_DIR/SimpleRouter/SimpleRouter/ViewModels/"*.swift SimpleRouter/ViewModels/ 2>/dev/null || true

# 创建 Assets.xcassets
echo "🎨 创建资源目录..."
mkdir -p SimpleRouter/Assets.xcassets/AppIcon.appiconset
mkdir -p SimpleRouter/Assets.xcassets/AccentColor.colorset

# 创建 AppIcon Contents.json
cat > SimpleRouter/Assets.xcassets/AppIcon.appiconset/Contents.json << 'EOF'
{
  "images" : [
    {
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF

# 创建 AccentColor Contents.json
cat > SimpleRouter/Assets.xcassets/AccentColor.colorset/Contents.json << 'EOF'
{
  "colors" : [
    {
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF

# 创建 Assets Contents.json
cat > SimpleRouter/Assets.xcassets/Contents.json << 'EOF'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF

# 创建 Info.plist
echo "📄 创建 Info.plist..."
cat > SimpleRouter/Info.plist << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>$(DEVELOPMENT_LANGUAGE)</string>
    <key>CFBundleExecutable</key>
    <string>$(EXECUTABLE_NAME)</string>
    <key>CFBundleIdentifier</key>
    <string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$(PRODUCT_NAME)</string>
    <key>CFBundlePackageType</key>
    <string>$(PRODUCT_BUNDLE_PACKAGE_TYPE)</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSRequiresIPhoneOS</key>
    <true/>
    <key>UIApplicationSceneManifest</key>
    <dict>
        <key>UIApplicationSupportsMultipleScenes</key>
        <false/>
    </dict>
    <key>UILaunchScreen</key>
    <dict/>
    <key>UIRequiredDeviceCapabilities</key>
    <array>
        <string>armv7</string>
    </array>
    <key>UISupportedInterfaceOrientations</key>
    <array>
        <string>UIInterfaceOrientationPortrait</string>
        <string>UIInterfaceOrientationLandscapeLeft</string>
        <string>UIInterfaceOrientationLandscapeRight</string>
    </array>
    <key>UISupportedInterfaceOrientations~ipad</key>
    <array>
        <string>UIInterfaceOrientationPortrait</string>
        <string>UIInterfaceOrientationPortraitUpsideDown</string>
        <string>UIInterfaceOrientationLandscapeLeft</string>
        <string>UIInterfaceOrientationLandscapeRight</string>
    </array>
</dict>
</plist>
EOF

# 生成简化的 project.pbxproj
echo "🔧 生成 Xcode 项目文件..."

# 收集所有 Swift 文件
SWIFT_FILES=""
FILE_REFS=""
BUILD_FILES=""
GROUP_FILES=""

# 生成唯一 ID 的函数
generate_id() {
    echo $(uuidgen | tr -d '-' | cut -c1-24)
}

PROJECT_ROOT_ID=$(generate_id)
MAIN_GROUP_ID=$(generate_id)
PRODUCTS_GROUP_ID=$(generate_id)
APP_GROUP_ID=$(generate_id)
VIEWS_GROUP_ID=$(generate_id)
SHARED_GROUP_ID=$(generate_id)
TARGET_ID=$(generate_id)
BUILD_CONFIG_LIST_ID=$(generate_id)
PROJECT_BUILD_CONFIG_LIST_ID=$(generate_id)
DEBUG_CONFIG_ID=$(generate_id)
RELEASE_CONFIG_ID=$(generate_id)
PROJECT_DEBUG_CONFIG_ID=$(generate_id)
PROJECT_RELEASE_CONFIG_ID=$(generate_id)
NATIVE_TARGET_ID=$(generate_id)
BUILD_PHASE_SOURCES_ID=$(generate_id)
BUILD_PHASE_FRAMEWORKS_ID=$(generate_id)
BUILD_PHASE_RESOURCES_ID=$(generate_id)
PRODUCT_REF_ID=$(generate_id)

# 创建项目目录
mkdir -p SimpleRouter.xcodeproj

cat > SimpleRouter.xcodeproj/project.pbxproj << 'PBXPROJ_START'
// !$*UTF8*$!
{
    archiveVersion = 1;
    classes = {
    };
    objectVersion = 56;
    objects = {
PBXPROJ_START

# 添加文件引用和构建文件
echo "" >> SimpleRouter.xcodeproj/project.pbxproj
echo "/* Begin PBXBuildFile section */" >> SimpleRouter.xcodeproj/project.pbxproj

find . -name "*.swift" -type f | while read file; do
    FILE_ID=$(generate_id)
    BUILD_ID=$(generate_id)
    echo "        $BUILD_ID /* $(basename $file) in Sources */ = {isa = PBXBuildFile; fileRef = $FILE_ID /* $(basename $file) */; };" >> SimpleRouter.xcodeproj/project.pbxproj
done

echo "/* End PBXBuildFile section */" >> SimpleRouter.xcodeproj/project.pbxproj

echo ""
echo "✅ 项目创建完成！"
echo ""
echo "📌 下一步操作:"
echo "   1. 打开 Xcode"
echo "   2. File → New → Project → iOS App"
echo "   3. 命名为 'SimpleRouter'"
echo "   4. 保存到: $XCODE_PROJECT_DIR"
echo "   5. 删除自动生成的 ContentView.swift"
echo "   6. 将以下文件夹拖入项目:"
echo "      - SimpleRouter/ (添加到 SimpleRouter target)"
echo "      - Shared/ (添加到 SimpleRouter target)"
echo ""
echo "   或者手动在 Xcode 中创建项目后，运行:"
echo "   open $XCODE_PROJECT_DIR"
echo ""
