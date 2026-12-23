#!/bin/bash
# AutoBuild Module by Hyy2001 <https://github.com/Hyy2001X/AutoBuild-Actions-BETA>
# AutoBuild DiyScript
# Git稀疏克隆，只克隆指定目录到本地
# 参数1是分支名, 参数2是仓库地址, 参数3是子目录，同一个仓库下载多个文件夹直接在后面跟文件名或路径，空格分开
function git_sparse_clone() {
  branch="$1" repourl="$2" && shift 2
  git clone --depth=1 -b "$branch" --single-branch --filter=blob:none --sparse "$repourl"
  repodir=$(echo "$repourl" | awk -F '/' '{print $(NF)}')
  cd "$repodir" && git sparse-checkout set "$@"
  mv -f "$@" ../
  cd .. && rm -rf "$repodir"
}

echo "开始 DIY 配置..."
echo "===================="

./scripts/feeds update -a

# golang 27.x
rm -rf feeds/packages/lang/golang
git clone --depth=1 https://github.com/sbwml/packages_lang_golang -b 27.x feeds/packages/lang/golang

# 移除 openwrt feeds 自带的核心库
rm -rf feeds/packages/net/{xray-core,v2ray-geodata,sing-box,chinadns-ng,dns2socks,hysteria,ipt2socks,microsocks,naiveproxy,shadowsocks-rust,shadowsocksr-libev,simple-obfs,tcping,v2ray-plugin,xray-plugin,geoview,shadow-tls,smartdns}
git clone https://github.com/Openwrt-Passwall/openwrt-passwall-packages package/passwall-packages

# 移除 openwrt feeds 过时的luci版本
rm -rf feeds/luci/applications/luci-app-passwall
git clone https://github.com/Openwrt-Passwall/openwrt-passwall package/passwall-luci
git clone https://github.com/Openwrt-Passwall/openwrt-passwall2 package/passwall-luci2

# 集客 AC 控制器
# rm -rf package/luci-app-gecoosac
# git clone --depth=1 https://github.com/laipeng668/luci-app-gecoosac package/luci-app-gecoosac

# Harbor File
rm -rf package/luci-app-harbor-file
git clone --depth=1 https://github.com/destan19/luci-app-harbor-file package/luci-app-harbor-file

# luci-app-openclash
rm -rf feeds/luci/applications/luci-app-openclash
git clone --depth=1 https://github.com/vernesong/OpenClash  package/OpenClash

# RUN插件小工具
rm -rf package/luci-app-run
git clone --depth=1 https://github.com/wukongdaily/luci-app-run package/luci-app-run

# luci-app-adguardhome / argon 主题：删掉 feeds 自带版本，换成下面拉取的版本
rm -rf feeds/luci/themes/luci-theme-argon
rm -rf feeds/luci/applications/luci-app-adguardhome

git clone --depth=1 https://github.com/qyv1exyiq8/luci-app-adguardhome package/luci-app-AAAAA
git clone --depth=1 https://github.com/jerrykuku/luci-theme-argon package/luci-theme-argon

# 下载luci-app-quickstart安装包
git_sparse_clone main https://github.com/linkease/nas-packages-luci luci/luci-app-quickstart
mv luci-app-quickstart package/luci-app-quickstart

# 下载quickstart后端包
git_sparse_clone master https://github.com/linkease/nas-packages network/services/quickstart
mv quickstart package/quickstart

sed -i 's/+luci-app-store//g' ./package/luci-app-quickstart/Makefile

# # store商店
# git clone --depth=1 https://github.com/linkease/istore-ui package/luci-app-store-ui
# git clone --depth=1 https://github.com/linkease/istore package/luci-app-store

./scripts/feeds install -a

# luci-app-autoupdate 内置默认反向代理 ghproxy.com 已停服（现跳转到 ghproxy.io），
# 统一替换为可用的 gh.ddlc.top（gh-proxy.com 会缓存 404 响应，release 转正后仍回旧内容），
# 避免 UCI 未设置 github_proxy 时回落到失效地址
while IFS= read -r AUTOUPDATE_FILE; do
    [ -n "${AUTOUPDATE_FILE}" ] || continue
    sed -i -e 's#https://ghproxy\.com#https://gh.ddlc.top#g' -e 's#https://gh-proxy\.com#https://gh.ddlc.top#g' "${AUTOUPDATE_FILE}"
    echo "已替换自动更新插件默认代理: ${AUTOUPDATE_FILE}"
done < <(grep -rlE 'https://(ghproxy|gh-proxy)\.com' feeds/luci/applications/luci-app-autoupdate 2>/dev/null || true)

# 唯一一次写入 .config：等 feeds install 后包符号齐全，=y / is not set 才不会被 defconfig 丢弃
CFG="${GITHUB_WORKSPACE}/Configs/${CONFIG_FILE:-}"
[ -n "${CONFIG_FILE:-}" ] && [ -f "${CFG}" ] && cat "${CFG}" >> .config
make defconfig

# 显示机型配置里被排除的包名，并逐项核对 .config 里的最终状态
if [ -n "${CONFIG_FILE:-}" ] && [ -f "${CFG}" ]; then
    EXCL_PKGS=$(sed -n 's/^# CONFIG_PACKAGE_\(.*\) is not set$/\1/p' "${CFG}" | tr -d '\r')
    echo "==== 排除项逐项核对 ===="
    for EPKG in ${EXCL_PKGS}; do
        if grep -qE "^CONFIG_PACKAGE_${EPKG}=y$" .config; then
            echo "  ${EPKG}: 仍被选中（有 select 残留）"
        else
            echo "  ${EPKG}: 已排除"
        fi
    done
fi

# ttyd 自动登录 root
sed -i 's|/bin/login|/bin/login -f root|g' feeds/packages/utils/ttyd/files/ttyd.config

# openwrt 地址
if [[ -z "${OP_IP:-}" ]]; then
    echo "::error::OP_IP 未设置，无法修改默认管理地址"
    exit 1
fi
sed -i "s/192\.168\.1\.1/${OP_IP}/g" package/base-files/files/bin/config_generate

######################
# 1. 根据 target_arch 匹配 AdGuard Home 架构
case "${target_arch}" in
    x86_64)
        ADG_ARCH="_linux_amd64"
        OC_ARCH="amd64-v1"
        ;;
    armv7 | armv7l)
        ADG_ARCH="_linux_armv7"
        OC_ARCH="armv7"
        ;;
    *)
        echo "❌ 不支持的架构: ${target_arch}"
        exit 1
        ;;
esac

# 内置AdGuardHome内核
ADG_VERSION="v1.0.2"
ADG_URL="https://github.com/AdguardTeam/AdGuardHome/releases/download/${ADG_VERSION}/AdGuardHome${ADG_ARCH}.tar.gz"
mkdir -p /tmp/agh
wget -qO- "$ADG_URL" | tar xz -C /tmp/agh
mkdir -p files/usr/bin
mv /tmp/agh/AdGuardHome/AdGuardHome files/usr/bin/
chmod 0755 files/usr/bin/AdGuardHome
rm -rf /tmp/agh

# 内置X86-clash内核
OC_URL="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-${OC_ARCH}.tar.gz"
mkdir -p files/etc/openclash/core
wget -qO- "$OC_URL" | tar xOvz > files/etc/openclash/core/clash_meta
chmod +x files/etc/openclash/core/clash*

# 1. 统一根据仓库名称，确定目标配置文件的路径
if [[ "${REPO_NAME}" == "immortalwrt" ]]; then
    ZZZ="package/emortal/default-settings/files/99-default-settings"
elif [[ "${REPO_NAME}" == "lede" ]]; then
    ZZZ="package/lean/default-settings/files/zzz-default-settings"
else
    echo "警告: 未知的 REPO_NAME (${REPO_NAME})，跳过默认配置修改"
    ZZZ=""
fi

# 2. 如果路径有效，先统一执行替换操作
if [[ -n "${ZZZ}" ]]; then
    # 替换掉原有的 exit 0 为注释
    sed -i '/^exit 0$/c\# 自定义配置' "${ZZZ}"
fi

# 3. 分别针对不同仓库，写入各自特有的配置内容，主路由注释，旁路由按需取消注释
if [[ "${REPO_NAME}" == "immortalwrt" ]]; then
    cat >> "${ZZZ}" <<-EOF
# 这里写入 immortalwrt 仓库特有的配置内容

# /etc/config/luci
uci set luci.main.lang='zh_cn' # 调整语言为简体中文
uci set luci.diag.ping=www.baidu.com # 调整网络诊断地址到www.baidu.com
uci set luci.diag.route=www.baidu.com # 调整网络诊断地址到www.baidu.com
uci set luci.diag.dns=www.baidu.com # 调整网络诊断地址到www.baidu.com
uci commit luci

# /etc/config/dropbear
uci set dropbear.main.Port='2222' # SSH端口设置为'2222'
uci set dropbear.main.PasswordAuth='on'
uci set dropbear.main.RootPasswordAuth='on'
uci commit dropbear

grep -q 'openwrt_menu_zh' /etc/profile || echo '[ -x /usr/bin/openwrt_menu_zh.sh ] && [ -t 0 ] && /usr/bin/openwrt_menu_zh.sh' >> /etc/profile
grep -q "alias menu" /etc/profile || echo "alias menu='/usr/bin/openwrt_menu_zh.sh'" >> /etc/profile
chmod +x /usr/share/AdGuardHome/addhost.sh
chmod +x /root/ipv6_notify.sh
(crontab -l 2>/dev/null; echo "0 */12 * * * /root/ipv6_notify.sh") | crontab -

EOF
elif [[ "${REPO_NAME}" == "lede" ]]; then
    cat >> "${ZZZ}" <<-EOF
# 这里写入 LEDE 仓库特有的配置内容

# /etc/config/luci
uci set luci.main.lang='zh_cn' # 调整语言为简体中文
uci set luci.diag.ping=www.baidu.com # 调整网络诊断地址到www.baidu.com
uci set luci.diag.route=www.baidu.com # 调整网络诊断地址到www.baidu.com
uci set luci.diag.dns=www.baidu.com # 调整网络诊断地址到www.baidu.com
uci commit luci

# /etc/config/dropbear
uci set dropbear.@dropbear[0].Port='2222' # SSH端口设置为'2222'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'
uci commit dropbear

grep -q 'openwrt_menu_zh' /etc/profile || echo '[ -x /usr/bin/openwrt_menu_zh.sh ] && [ -t 0 ] && /usr/bin/openwrt_menu_zh.sh' >> /etc/profile
grep -q "alias menu" /etc/profile || echo "alias menu='/usr/bin/openwrt_menu_zh.sh'" >> /etc/profile
chmod +x /usr/share/AdGuardHome/addhost.sh
chmod +x /root/ipv6_notify.sh
(crontab -l 2>/dev/null; echo "0 */12 * * * /root/ipv6_notify.sh") | crontab -

EOF
fi

echo "结束 DIY 配置..."
echo "===================="

Firmware_Diy_1() {
    echo "[Firmware_Diy_1] 开始..."
    # 定义工作目录
    WORK="${GITHUB_WORKSPACE}/openwrt"
    # 切换到工作目录
    cd "${WORK}" || return 1
    # 根据源码仓库类型提取并输出内核信息
    # 修改点：将 ${{ env.REPO_NAME }} 改为标准的 Shell 变量 ${REPO_NAME}
    if [[ "${REPO_NAME}" == "immortalwrt" || "${REPO_NAME}" == "lede" ]]; then
        # 从 .config 中提取目标平台与子目标
        DEVICE_TARGET="$(awk -F '=' '/^CONFIG_TARGET_[^_]+=y$/ {sub(/^CONFIG_TARGET_/,"",$1); print $1; exit}' .config)"
        DEVICE_SUBTARGET="$(awk -F '=' '/^CONFIG_TARGET_[^=]+_[^=]+=y$/ {sub(/^CONFIG_TARGET_/,"",$1); print $1; exit}' .config)"
        if [[ -z "${DEVICE_TARGET}" || -z "${DEVICE_SUBTARGET}" ]]; then
            echo "::error::无法从 .config 解析 DEVICE_TARGET / DEVICE_SUBTARGET"
            exit 1
        fi
        echo "DEVICE_TARGET=$DEVICE_TARGET" >> $GITHUB_ENV
        echo "DEVICE_SUBTARGET=$DEVICE_SUBTARGET" >> $GITHUB_ENV
        if [[ "${REPO_NAME}" == "immortalwrt" ]]; then
            echo " 当前源码: ImmortalWrt"
        else
            # 这里把 lede 默认密码那一行注释掉，不再由 zzz-default-settings 改密码；
            sed -i 's@.*CYXluq4wUazHjmCDBCqXF@#&@g' package/lean/default-settings/files/zzz-default-settings
            echo " 当前源码: LEDE"
        fi
    fi
    # 生成 luci-app-autoupdate 元数据（仅 x86_64）
    if [[ "${target_arch}" == "x86_64" ]]; then
        COMPILE_DATE="$(date +'%s')"
        # 主/旁固件分开发布：模式进 tag 与 edition。
        # 固件内的 release_download 由下面同一个 AUTOUPDATE_TAG 拼出，与工作流上传目标天然一致。
        AUTOUPDATE_MODE="${ROUTER_MODE:-main}"
        AUTOUPDATE_TAG="Update-${REPO_NAME}-${AUTOUPDATE_MODE}"
        AUTOUPDATE_SOURCE="${REPO_NAME}"
        AUTOUPDATE_EDITION="${REPO_NAME}-${AUTOUPDATE_MODE}-x86"
        TARGET_PROFILE="${DEVICE_TARGET}-${DEVICE_SUBTARGET}"
        CURRENT_FIRMWARE="${AUTOUPDATE_SOURCE}-${TARGET_PROFILE}-${COMPILE_DATE}"
        metadata_path="package/base-files/files/etc/openwrt_update"
        mkdir -p "$(dirname "$metadata_path")"
        cat > "$metadata_path" <<EOF
GITHUB_LINK="https://github.com/${GITHUB_REPOSITORY}"
GITHUB_PROXY="https://gh.ddlc.top"
RELEASE_DOWNLOAD="https://github.com/${GITHUB_REPOSITORY}/releases/download/${AUTOUPDATE_TAG}"
SOURCE="${AUTOUPDATE_SOURCE}"
LUCI_EDITION="${AUTOUPDATE_EDITION}"
FIRMWARE_VERSION="${CURRENT_FIRMWARE}"
TARGET_BOARD="x86"
DEVICE_MODEL="${TARGET_PROFILE}"
FIRMWARE_SUFFIX=".img.gz"
EOF
        chmod 0755 "$metadata_path"
        # 通过 uci-defaults 脚本写入 UCI 配置，避免与插件自带的 /etc/config/autoupdate 文件冲突
        # 这样 LuCI 界面打开即显示正确值，点"保存并应用"也不会把默认值覆盖进 /etc/openwrt_update
        uci_defaults_path="package/base-files/files/etc/uci-defaults/99-autoupdate"
        mkdir -p "$(dirname "$uci_defaults_path")"
        cat > "$uci_defaults_path" <<EOF
#!/bin/sh
uci set autoupdate.@login[0].github='https://github.com/${GITHUB_REPOSITORY}'
uci set autoupdate.@login[0].github_proxy='https://gh.ddlc.top'
uci set autoupdate.@login[0].release_download='https://github.com/${GITHUB_REPOSITORY}/releases/download/${AUTOUPDATE_TAG}'
uci set autoupdate.@login[0].source='${AUTOUPDATE_SOURCE}'
uci set autoupdate.@login[0].luci_edition='${AUTOUPDATE_EDITION}'
uci set autoupdate.@login[0].firmware_version='${CURRENT_FIRMWARE}'
uci set autoupdate.@login[0].target_board='x86'
uci set autoupdate.@login[0].device_model='${TARGET_PROFILE}'
uci set autoupdate.@login[0].firmware_suffix='.img.gz'
uci set autoupdate.@login[0].use_no_config_update='1'
uci commit autoupdate
exit 0
EOF
        chmod 0755 "$uci_defaults_path"
        echo "COMPILE_DATE=$COMPILE_DATE" >> $GITHUB_ENV
        echo "AUTOUPDATE_TAG=$AUTOUPDATE_TAG" >> $GITHUB_ENV
        echo "AUTOUPDATE_SOURCE=$AUTOUPDATE_SOURCE" >> $GITHUB_ENV
        echo "AUTOUPDATE_EDITION=$AUTOUPDATE_EDITION" >> $GITHUB_ENV
        echo "TARGET_PROFILE=$TARGET_PROFILE" >> $GITHUB_ENV
        echo "CURRENT_FIRMWARE=$CURRENT_FIRMWARE" >> $GITHUB_ENV
        echo "✅ luci-app-autoupdate 元数据已生成: $metadata_path"
        echo "✅ luci-app-autoupdate UCI 默认值脚本已生成: $uci_defaults_path"
    fi
}

Firmware_Diy_2() {
    if [[ "${BUILTIN_CONFIG}" == "true" ]]; then
        if [[ -z "${CONFIG_REPO_URL}" ]]; then
            echo "::error::BUILTIN_CONFIG 已启用，但未提供 CONFIG_REPO_URL 环境变量。"
            exit 1
        fi
        echo "正在克隆内置配置文件..."
        rm -rf BUILTIN_CONFIG
        if ! git clone -q "${CONFIG_REPO_URL}" -b master; then
            echo "::error::克隆 BUILTIN_CONFIG 仓库失败"
            exit 1
        fi
        echo "✅ 内置配置仓库克隆完成"
        echo "内置配置仓库的目录结构如下:"
        ls -la BUILTIN_CONFIG
        echo "当前源码类型为: [${REPO_NAME}]"
        # 根据 REPO_NAME 确定源目录
        if [[ "${REPO_NAME}" == "immortalwrt" ]]; then
            SOURCE_DIR="BUILTIN_CONFIG/immortalwrt/files"
        elif [[ "${REPO_NAME}" == "lede" ]]; then
            SOURCE_DIR="BUILTIN_CONFIG/lede/files"
        else
            echo "::warning::未知的源码类型 (${REPO_NAME})，跳过配置文件移动"
            return 0
        fi
        # 【关键】在移动前检查源目录是否存在
        if [[ ! -d "${SOURCE_DIR}" ]]; then
            echo "::error::源目录 ${SOURCE_DIR} 不存在！请检查仓库结构或源码类型是否正确。"
            exit 1
        fi
        # 【安全校验】确保当前处于 OpenWrt 源码根目录
        if [[ ! -d "package" ]]; then
            echo "::error::当前不在 OpenWrt 源码根目录，拒绝移动 files 以防路径错误！"
            exit 1
        fi
        echo "正在将 ${SOURCE_DIR} 同步到当前目录的 files 文件夹下..."
        mkdir -p files
        # 【注意】源路径带 / 表示同步目录内的内容；目标路径为当前目录下的 files
        rsync -av "${SOURCE_DIR}/" files/
        # 编译期定死路由角色：把 91-network-mode 里的 __ROUTE_MODE__ 替换成 main / bypass
        ROUTE_MODE_RESOLVED="${ROUTER_MODE:-main}"
        case "${ROUTE_MODE_RESOLVED}" in
            main|bypass) ;;
            *)
                echo "::error::ROUTER_MODE 只能是 main 或 bypass，当前为 [${ROUTE_MODE_RESOLVED}]"
                exit 1
                ;;
        esac
        MODE_FILES="files/etc/uci-defaults/90-network-base files/etc/uci-defaults/91-network-mode"
        WRITTEN_MODE_FILES=""
        for ND_MODE_FILE in ${MODE_FILES}; do
            if [[ -f "${ND_MODE_FILE}" ]]; then
                sed -i "s/__ROUTE_MODE__/${ROUTE_MODE_RESOLVED}/g" "${ND_MODE_FILE}"
                if grep -q "__ROUTE_MODE__" "${ND_MODE_FILE}"; then
                    echo "::error::${ND_MODE_FILE} 中的 __ROUTE_MODE__ 未被替换"
                    exit 1
                fi
                chmod 0755 "${ND_MODE_FILE}"
                WRITTEN_MODE_FILES="${WRITTEN_MODE_FILES:+${WRITTEN_MODE_FILES} }${ND_MODE_FILE##*/}"
            else
                echo "::warning::未找到 ${ND_MODE_FILE}"
            fi
        done
        echo "路由角色已写入 [${WRITTEN_MODE_FILES:-无}]（含 LAN 地址）: ${ROUTE_MODE_RESOLVED}"

        # 中文交互菜单：加执行权限 + 插入非交互检测（防止WinSCP卡住）
        if [ -f files/usr/bin/openwrt_menu_zh.sh ]; then
            sed -i '2a [ -t 0 ] || exit 0' files/usr/bin/openwrt_menu_zh.sh
            chmod +x files/usr/bin/openwrt_menu_zh.sh
            echo "✅ 中文菜单脚本已处理: files/usr/bin/openwrt_menu_zh.sh"
        else
            echo "⚠️  未找到中文菜单脚本 files/usr/bin/openwrt_menu_zh.sh，跳过"
        fi
        # 【验证】检查目标目录是否生成且非空
        if [[ -d "files" && -n "$(ls -A files)" ]]; then
            echo "✅ 文件同步成功！当前 files 目录内容如下:"
        else
            echo "::error::文件同步失败或 files 目录为空。"
            exit 1
        fi
        # 清理临时克隆的仓库
        rm -rf BUILTIN_CONFIG
    fi
}
