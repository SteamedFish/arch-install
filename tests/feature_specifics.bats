#!/usr/bin/env bats
# tests/feature_specifics.bats — sections 7/8/8b/9/10/12-19: 跨模块专项断言
# 把大量 check 转 @test,保证失败定位精确
# shellcheck disable=SC2314  # bats 中 `! assert_*` 是合法且唯一的最后命令,SC2314 误报
load test_helper
setup() {
    setup_repo_root
    ensure_dryrun_config
}
teardown() {
    if [[ ${DRYRUN_CLEANUP_CONFIG:-0} == 1 ]]; then
        rm -f config/config.sh
    fi
}

# ============================================================
# section 7: 专项断言
# ============================================================

@test "section 7: debug 模块存在" {                   [[ -f modules/debug.sh ]]; }
@test "section 7: gaming 含 archlinuxcn 包(an-anime-game-launcher-bwrap)" {
    assert_file_contains modules/gaming.sh 'an-anime-game-launcher-bwrap'
}
@test "section 7: cachyos 查询最新版(_cachyos_latest_pkg_url)" {
    assert_file_contains distro/cachyos.sh '_cachyos_latest_pkg_url'
}
@test "section 7: cachyos 支持自有 mirrorlist(MY_CACHYOS_MIRRORLIST)" {
    assert_file_contains distro/cachyos.sh 'MY_CACHYOS_MIRRORLIST'
}
@test "section 7: arch-install 支持 --cputype" {
    assert_file_contains arch-install -- '--cputype'
}
@test "section 7: KDE 专属应用在 desktop-kde(dolphin)" {
    assert_word_in_file modules/desktop-kde.sh 'dolphin'
}
@test "section 7: gui-apps 不含 KDE 系统应用(dolphin/kate)" {
    ! grep -qwE 'dolphin|kate' modules/gui-apps.sh
}
@test "section 7: gui-apps 含 neochat(社交客户端)" {
    assert_word_in_file modules/gui-apps.sh 'neochat'
}
@test "section 7: gui-apps 含 tokodon(社交客户端)" {
    assert_word_in_file modules/gui-apps.sh 'tokodon'
}
@test "section 7: desktop-kde 不再含 neochat" {
    ! grep -qw 'neochat' modules/desktop-kde.sh
}
@test "section 7: desktop-kde 不再含 tokodon" {
    ! grep -qw 'tokodon' modules/desktop-kde.sh
}
@test "section 7: --modules 输出含 desktop-niri" {
    modules_list=$(./arch-install --modules 2>/dev/null)
    assert_str_contains "$modules_list" "desktop-niri"
}
@test "section 7: desktop-niri 原生 swaylock 仅非 cachyos 分支" {
    assert_file_contains_literal modules/desktop-niri.sh 'pkgs+=(swaylock)'
}
@test "section 7: desktop-niri 不再无条件装原生 swaylock(swaybg swaylock 一行)" {
    ! assert_file_contains modules/desktop-niri.sh 'swaybg swaylock'
}
@test "section 7: desktop-niri 装 cachyos-niri-settings(含 swaylock-effects-git)" {
    assert_file_contains modules/desktop-niri.sh 'pacman_install cachyos-niri-settings'
}

# ============================================================
# section 8: 第二轮需求断言
# ============================================================

@test "section 8: ssh 要求默认公钥(MY_SSH_PUBKEYS)" {
    assert_file_contains modules/ssh.sh 'MY_SSH_PUBKEYS'
}
@test "section 8: ssh 写 authorized_keys" {
    assert_file_contains modules/ssh.sh 'authorized_keys'
}
@test "section 8: ssh 首启生成 host key(sshdgenkeys)" {
    assert_file_contains modules/ssh.sh 'sshdgenkeys'
}
@test "section 8: ananicy-cpp 仅 cachyos" {
    assert_file_contains modules/gaming.sh 'DISTRO == cachyos'
}
@test "section 8: archcn 包接管镜像列表(archlinuxcn-mirrorlist-git)" {
    assert_file_contains modules/pacman.sh 'archlinuxcn-mirrorlist-git'
}
@test "section 8: original 用 pacman-mirrorlist 包" {
    assert_file_contains modules/pacman.sh 'pacman_install pacman-mirrorlist'
}

# ============================================================
# section 8b: multilib 由 distro_setup_repos 启用
# ============================================================

@test "section 8b: arch distro_setup_repos 启用 multilib" {
    assert_file_contains distro/arch.sh 'multilib'
}
@test "section 8b: cachyos distro_setup_repos 启用 multilib" {
    assert_file_contains distro/cachyos.sh 'multilib'
}
@test "section 8b: pacman 模块不再 uncomment multilib 段(已下放 distro)" {
    ! assert_file_contains modules/pacman.sh 's/^#\[multilib\]'
}

# ============================================================
# section 9: 内存选项断言
# ============================================================

@test "section 9: mem-zram 与 mem-zswap 互斥" {
    assert_file_contains modules/mem-zram.sh 'echo mem-zswap'
}
@test "section 9: mem-zswap 与 mem-zram 互斥" {
    assert_file_contains modules/mem-zswap.sh 'echo mem-zram'
}
@test "section 9: mem-zram 装 zram-generator" {
    assert_file_contains modules/mem-zram.sh 'pacman_install zram-generator'
}
@test "section 9: mem-zswap 用 tmpfiles 配置" {
    assert_file_contains modules/mem-zswap.sh 'tmpfiles.d/zswap.conf'
}
@test "section 9: mem-zswap 启用 zstd(compressor)" {
    assert_file_contains modules/mem-zswap.sh 'compressor - - - - zstd'
}
@test "section 9: mem-zswap 建 btrfs swapfile" {
    assert_file_contains modules/mem-zswap.sh 'btrfs filesystem mkswapfile'
}
@test "section 9: mem-zswap 依赖 filesystems" {
    assert_file_contains modules/mem-zswap.sh 'echo filesystems'
}
@test "section 9: swapfile 大小可配置(MY_SWAP_SIZE)" {
    assert_file_contains modules/mem-zswap.sh 'MY_SWAP_SIZE'
}
@test "section 9: MY_SWAP_SIZE=0 退回 zram" {
    assert_file_contains modules/mem-zswap.sh 'zram-generator'
}
@test "section 9: random-seed 清理" {
    assert_file_contains arch-install 'random-seed'
}
@test "section 9: pacman.conf UseSyslog" {
    assert_file_contains modules/pacman.sh 'UseSyslog'
}
@test "section 9: atd 默认启用" {
    assert_file_contains modules/cli-tools.sh 'atd.service'
}
@test "section 9: 镜像稀疏分配(preallocation=off)" {
    assert_file_contains lib/disk.sh 'preallocation=off'
}
@test "section 9: 镜像清理时 fstrim" {
    assert_file_contains lib/disk.sh 'fstrim'
}
@test "section 9: config 模板含 MY_SWAP_SIZE" {
    assert_file_contains config/config.example.sh 'MY_SWAP_SIZE'
}
@test "section 9: boot entry 支持 MY_KERNEL_PARAMS" {
    assert_file_contains lib/disk.sh 'MY_KERNEL_PARAMS'
}
@test "section 9: config 模板含 MY_KERNEL_PARAMS" {
    assert_file_contains config/config.example.sh 'MY_KERNEL_PARAMS'
}
@test "section 9: server profile 默认 mem-zswap" {
    assert_file_contains profiles/server.conf 'mem-zswap'
}
@test "section 9: desktop profile 默认 mem-zswap" {
    assert_file_contains profiles/desktop.conf 'mem-zswap'
}

# ============================================================
# section 10: GPGPU 模块断言
# ============================================================

@test "section 10: gpgpu 读 MY_GPGPU" {
    assert_file_contains modules/gpgpu.sh 'MY_GPGPU'
}
@test "section 10: gpgpu 公共包装 ocl-icd+clinfo" {
    assert_file_contains modules/gpgpu.sh 'ocl-icd clinfo opencl-headers'
}
@test "section 10: gpgpu amd 用 ROCm" {
    assert_file_contains modules/gpgpu.sh 'rocm-opencl-runtime rocm-hip-runtime hip-runtime-amd'
}
@test "section 10: gpgpu nvidia 用 cuda" {
    assert_file_contains modules/gpgpu.sh 'opencl-nvidia cuda'
}
@test "section 10: gpgpu intel 用 NEO" {
    assert_file_contains modules/gpgpu.sh 'intel-compute-runtime'
}
@test "section 10: gpgpu 空值 skip" {
    assert_file_contains modules/gpgpu.sh 'return 0'
}
@test "section 10: gpgpu 不进 profiles" {
    assert_dirs_no_match profiles -- 'gpgpu'
}
@test "section 10: config 模板含 MY_GPGPU" {
    assert_file_contains config/config.example.sh 'MY_GPGPU'
}
@test "section 10: growfs 补写 fstab x-systemd.growfs" {
    assert_file_contains modules/growfs.sh 'x-systemd.growfs'
}
@test "section 10: base genfstab 剔除宿主 swap 泄漏" {
    assert_file_contains modules/base.sh 'awk '"'"'\$3 != "swap"'"'"''
}
@test "section 10: growfs 补丁带行数防护(fstab.growfs-new)" {
    assert_file_contains modules/growfs.sh 'fstab.growfs-new'
}
@test "section 10: growfs 不依赖不存在的 GrowFileSystem=" {
    ! assert_file_contains modules/growfs.sh 'GrowFileSystem='
}
@test "section 10: wait-online 改 --any" {
    assert_file_contains modules/network-networkd.sh -- --any
}
@test "section 10: network-networkd disable systemd-resolved.service" {
    assert_file_contains modules/network-networkd.sh 'disable systemd-resolved.service'
}
@test "section 10: network-networkd 反向 enable varlink socket(防 Also= 联动禁掉)" {
    assert_file_contains modules/network-networkd.sh 'systemd-resolved-varlink.socket'
}
@test "section 10: network-networkd 反向 enable monitor socket(防 Also= 联动禁掉)" {
    assert_file_contains modules/network-networkd.sh 'systemd-resolved-monitor.socket'
}
@test "section 10: network-networkd symlink /etc/resolv.conf 到 stub-resolv.conf" {
    assert_file_contains modules/network-networkd.sh 'stub-resolv.conf'
}
@test "section 10: network-networkd resolv.conf symlink 必须宿主侧(arch-chroot bind 致 EBUSY)" {
    # arch-chroot 把宿主 /etc/resolv.conf bind 进 chroot,chroot 内 ln -sf 替换它
    # 必报 Device or resource busy(limine 构建实测)。必须宿主侧 $MNT_DIR 操作。
    assert_file_contains_literal modules/network-networkd.sh 'ln -sf /run/systemd/resolve/stub-resolv.conf "$MNT_DIR/etc/resolv.conf"'
    run grep -cF 'chroot_run ln -sf /run/systemd/resolve/stub-resolv.conf' modules/network-networkd.sh
    [[ $output == 0 ]]
}
@test "section 10: network-networkd disable 必须在 enable socket 之前(顺序敏感)" {
    # 跳过注释行:实际命令 `disable systemd-resolved.service` 与
    # `enable systemd-resolved-varlink.socket systemd-resolved-monitor.socket`
    # 各只出现一次(注释里也会提字符串,grep -n 会先命中注释行)
    local f=modules/network-networkd.sh
    local d e
    d=$(grep -n '^[^#]*disable systemd-resolved.service' "$f" | head -1 | cut -d: -f1)
    e=$(grep -n '^[^#]*enable systemd-resolved-varlink.socket' "$f" | head -1 | cut -d: -f1)
    [[ -n $d && -n $e && $d -lt $e ]] || {
        echo "disable (line $d) must precede enable (line $e)" >&2
        return 1
    }
}
@test "section 10: ESP 挂载 fmask=0077" {
    assert_file_contains lib/disk.sh 'fmask=0077'
}
@test "section 10: btrfs journal NOCOW(chattr +C)" {
    assert_file_contains_literal lib/disk.sh 'chattr +C'
}
@test "section 10: NOCOW 仅 btrfs 根(fstype 守卫)" {
    assert_file_contains lib/disk.sh 'output FSTYPE'
    assert_file_contains lib/disk.sh 'fstype != btrfs'
}
@test "section 10: 主入口给 /var/log/journal 设 NOCOW" {
    assert_file_contains arch-install 'btrfs_nocow_dir /var/log/journal'
}
@test "section 10: auditd 给 /var/log/audit 设 NOCOW" {
    assert_file_contains modules/auditd.sh 'btrfs_nocow_dir /var/log/audit'
}
@test "section 10: virt 给 /var/lib/libvirt/images 设 NOCOW" {
    assert_file_contains modules/virt.sh 'btrfs_nocow_dir /var/lib/libvirt/images'
}

# ============================================================
# section 12: 新增安装包断言
# ============================================================

@test "section 12: gui-apps cachyos 装 cachyos-firefox-settings" {
    assert_file_contains modules/gui-apps.sh 'cachyos-firefox-settings'
}
@test "section 12: gui-apps cachyos-firefox-settings 受 DISTRO 守卫" {
    assert_file_contains modules/gui-apps.sh 'DISTRO.*cachyos'
}
@test "section 12: dev-tools 含 opencode" {
    assert_word_in_file modules/dev-tools.sh 'opencode'
}
@test "section 12: dev-tools 含 shellcheck" {
    assert_word_in_file modules/dev-tools.sh 'shellcheck'
}
@test "section 12: dev-tools 含 tree-sitter-cli(nvim 需要)" {
    assert_word_in_file modules/dev-tools.sh 'tree-sitter-cli'
}
@test "section 12: dev-tools 含 bash-language-server" {
    assert_word_in_file modules/dev-tools.sh 'bash-language-server'
}
@test "section 12: dev-tools 含 bats" {
    assert_word_in_file modules/dev-tools.sh 'bats'
}
@test "section 12: dev-tools 含 lua-language-server" {
    assert_word_in_file modules/dev-tools.sh 'lua-language-server'
}
@test "section 12: dev-tools 含 ruff" {
    assert_word_in_file modules/dev-tools.sh 'ruff'
}
@test "section 12: dev-tools 含 uv" {
    assert_word_in_file modules/dev-tools.sh 'uv'
}
@test "section 12: dev-tools 含 biome" {
    assert_word_in_file modules/dev-tools.sh 'biome'
}
@test "section 12: dev-tools 含 yaml-language-server" {
    assert_word_in_file modules/dev-tools.sh 'yaml-language-server'
}
@test "section 12: dev-tools 含 pyright" {
    assert_word_in_file modules/dev-tools.sh 'pyright'
}
@test "section 12: dev-tools 含 gopls" {
    assert_word_in_file modules/dev-tools.sh 'gopls'
}
@test "section 12: dev-tools 含 rust-analyzer" {
    assert_word_in_file modules/dev-tools.sh 'rust-analyzer'
}
@test "section 12: dev-tools 不含 wakatime(AUR-only)" {
    ! assert_line_match modules/dev-tools.sh '^\s+pacman_install.*wakatime'
}
@test "section 12: dev-tools 不含 yadm(归 base)" {
    ! assert_line_match modules/dev-tools.sh '^\s+pacman_install.*yadm'
}
@test "section 12: dev-tools 不含 git-crypt(归 security)" {
    ! assert_line_match modules/dev-tools.sh '^\s+pacman_install.*git-crypt'
}
@test "section 12: dev-tools 不含 pass/passff-host(归 security)" {
    ! assert_line_match modules/dev-tools.sh '^\s+pacman_install.*(pass|passff-host)'
}
@test "section 12: dev-tools 不含 shfmt(cli-tools 已含)" {
    ! assert_line_match modules/dev-tools.sh '^\s+pacman_install.*shfmt'
}
@test "section 12: security 含 pass" {
    assert_word_in_file modules/security.sh 'pass'
}
@test "section 12: security 含 passff-host" {
    assert_word_in_file modules/security.sh 'passff-host'
}
@test "section 12: security 含 git-crypt" {
    assert_word_in_file modules/security.sh 'git-crypt'
}
@test "section 12: base 无条件装 yadm(zsh yadm 一行)" {
    assert_file_contains modules/base.sh 'pacman_install zsh yadm'
}
@test "section 12: keyfile 分支不重复装 yadm(git git-crypt yadm)" {
    ! assert_file_contains modules/base.sh 'pacman_install git git-crypt yadm'
}
@test "section 12: cli-tools 含 shfmt(历史归属)" {
    assert_word_in_file modules/cli-tools.sh 'shfmt'
}
@test "section 12: desktop-kde cachyos 装 cachyos-themes-sddm" {
    assert_file_contains modules/desktop-kde.sh 'cachyos-themes-sddm'
}
@test "section 12: cachyos distro_post_install 不装 systemd-boot-manager(/efi+/boot 双区不兼容)" {
    ! assert_line_match distro/cachyos.sh '^[^#]*systemd-boot-manager'
}

# ============================================================
# section 13: zfs 模块断言
# ============================================================

@test "section 13: zfs 不进 profiles(--extra-modules 显式启用)" {
    ! grep -rqw zfs profiles/
}
@test "section 13: zfs cachyos 用内核匹配模块包(\${KERNEL_PKG}-zfs)" {
    assert_file_contains modules/zfs.sh '\$\{KERNEL_PKG\}-zfs'
}
@test "section 13: zfs arch 走 archzfs 仓库(zfs-linux)" {
    assert_file_contains modules/zfs.sh 'archzfs/zfs-linux'
}
@test "section 13: zfs 用户态工具钉同源仓库(cachyos)" {
    assert_file_contains modules/zfs.sh 'cachyos/zfs-utils'
}
@test "section 13: zfs 用户态工具钉同源仓库(arch)" {
    assert_file_contains modules/zfs.sh 'archzfs/zfs-utils'
}
@test "section 13: zfs 启用导入/挂载服务" {
    assert_file_contains modules/zfs.sh 'zfs-import-cache.service zfs-mount.service'
}
@test "section 13: archzfs 段指向 GitHub Releases 分发" {
    assert_file_contains modules/zfs.sh 'releases/download/experimental'
}
@test "section 13: --modules 输出含 zfs" {
    modules_list=$(./arch-install --modules 2>/dev/null)
    assert_str_contains "$modules_list" "zfs"
}
@test "section 13: dry-run 接受 --extra-modules zfs" {
    ./arch-install --target /tmp/x.img --profile server --extra-modules zfs \
        --distro cachyos --cachyos-kernel server --dry-run >/dev/null 2>&1
}

# ============================================================
# section 14: cachyos 仓库等级检测回归
# ============================================================

@test "section 14: 等级检测要求 ld.so supported 标记" {
    assert_file_contains_literal distro/cachyos.sh "x86-64-v4 (supported'"
}
@test "section 14: 等级检测不再裸匹配级别字符串" {
    ! assert_file_contains distro/cachyos.sh 'grep -q x86-64-v4 <'
}

# ============================================================
# section 15: 跨等级构建(qemu-user 模拟)
# ============================================================

@test "section 15: 宿主能力与目标等级分离检测(_cachyos_host_level)" {
    assert_file_contains distro/cachyos.sh '_cachyos_host_level'
}
@test "section 15: 等级序比较函数存在(_cachyos_level_rank)" {
    assert_file_contains distro/cachyos.sh '_cachyos_level_rank'
}
@test "section 15: 动磁盘前预检模拟依赖(_cachyos_preflight_emulation)" {
    assert_file_contains arch-install '_cachyos_preflight_emulation'
}
@test "section 15: 缺 qemu-user-static 时提示安装" {
    assert_file_contains lib/chroot.sh 'qemu-user-static'
}
@test "section 15: 模拟走显式 qemu 前缀执行" {
    # shellcheck disable=SC2016  # 字面匹配(grep -F),$ 是源码字符不是变量
    grep -qF 'exec chroot "$mnt" "$emu"' lib/chroot.sh
}
@test "section 15: 静态解释器复制进目标系统(_chroot_stage_emulator)" {
    assert_file_contains lib/chroot.sh '_chroot_stage_emulator'
}
@test "section 15: 模拟模式设 QEMU_CPU=max" {
    assert_file_contains lib/chroot.sh 'QEMU_CPU=max'
}
@test "section 15: 模拟用静态解释器(qemu-x86_64-static)" {
    grep -qF 'qemu-x86_64-static' lib/chroot.sh
}

# ============================================================
# section 16: v4 不可模拟硬限制(回归防护)
# ============================================================

@test "section 16: 预检对超宿主等级直接拒绝" {
    assert_file_contains distro/cachyos.sh '高于宿主执行能力'
}
@test "section 16: 拒绝消息说明 AVX-512 原因" {
    assert_file_contains distro/cachyos.sh 'AVX-512'
}

# ============================================================
# section 17: ARP 行为修正(多接口机器)
# ============================================================

@test "section 17: sysctl 设 all.arp_ignore=1" {
    assert_file_contains modules/sysctl.sh 'net.ipv4.conf.all.arp_ignore = 1'
}
@test "section 17: sysctl 设 default.arp_ignore=1" {
    assert_file_contains modules/sysctl.sh 'net.ipv4.conf.default.arp_ignore = 1'
}
@test "section 17: sysctl 设 all.arp_announce=2" {
    assert_file_contains modules/sysctl.sh 'net.ipv4.conf.all.arp_announce = 2'
}
@test "section 17: sysctl 设 default.arp_announce=2" {
    assert_file_contains modules/sysctl.sh 'net.ipv4.conf.default.arp_announce = 2'
}
@test "section 17: sysctl 不设 lo.arp_*(LVS-DR/VRRP 才需要)" {
    ! assert_file_contains modules/sysctl.sh 'conf.lo.arp_'
}

# ============================================================
# section 18: sysctl 审查修正(2026-08-23)
# ============================================================

@test "section 18: sysctl 不设 mmap_rnd_bits(sanitizer 兼容)" {
    ! assert_file_contains modules/sysctl.sh '^vm\.mmap_rnd'
}
@test "section 18: sysctl rmem_default 回落 262144" {
    assert_file_contains modules/sysctl.sh 'net.core.rmem_default = 262144'
}
@test "section 18: sysctl wmem_default 回落 262144" {
    assert_file_contains modules/sysctl.sh 'net.core.wmem_default = 262144'
}
@test "section 18: sysctl 保持 rmem_max 512MiB" {
    assert_file_contains modules/sysctl.sh 'net.core.rmem_max = 536870912'
}
@test "section 18: sysctl 保持 wmem_max 512MiB" {
    assert_file_contains modules/sysctl.sh 'net.core.wmem_max = 536870912'
}
@test "section 18: mem-zswap 写 page-cluster=0(sysctl)" {
    assert_file_contains modules/mem-zswap.sh 'vm.page-cluster = 0'
}
@test "section 18: mem-zswap sysctl 落点 70-zswap.conf" {
    assert_file_contains modules/mem-zswap.sh '70-zswap.conf'
}

# ============================================================
# section 19: zram 路径补全(2026-08-23)
# ============================================================

@test "section 19: mem-zram 关 zswap(tmpfiles)" {
    assert_file_contains modules/mem-zram.sh 'zswap/parameters/enabled - - - - 0'
}
@test "section 19: mem-zram sysctl swappiness=180" {
    assert_file_contains modules/mem-zram.sh 'vm.swappiness = 180'
}
@test "section 19: mem-zram sysctl 关 watermark boost" {
    assert_file_contains modules/mem-zram.sh 'vm.watermark_boost_factor = 0'
}
@test "section 19: mem-zram sysctl watermark_scale=125" {
    assert_file_contains modules/mem-zram.sh 'vm.watermark_scale_factor = 125'
}
@test "section 19: mem-zram sysctl page-cluster=0" {
    assert_file_contains modules/mem-zram.sh 'vm.page-cluster = 0'
}
@test "section 19: mem-zram sysctl vfs_cache_pressure=50" {
    assert_file_contains modules/mem-zram.sh 'vm.vfs_cache_pressure = 50'
}
@test "section 19: mem-zswap zram 回退分支同款配套" {
    assert_file_contains modules/mem-zswap.sh '70-zram.conf'
    assert_file_contains modules/mem-zswap.sh 'zswap-off.conf'
}

# ============================================================
# section 20: --bootloader 选项(systemd-boot | limine,2026-10-23)
# 调研依据:limine-mkinitcpio-hook 1.40.0-1 包源码(USTC 镜像下载,解包实测)
# ============================================================

@test "section 20: 默认 bootloader 为 systemd-boot" {
    assert_file_contains arch-install 'BOOTLOADER="systemd-boot"'
}
@test "section 20: usage 含 --bootloader" {
    assert_file_contains arch-install -- '--bootloader'
}
@test "section 20: prescan skip 列表含 --bootloader(取值参数)" {
    grep -qF -- '--cachyos-repo|--bootloader|' arch-install
}
@test "section 20: parse_args 解析 --bootloader" {
    assert_file_contains_literal arch-install '--bootloader) BOOTLOADER=$2'
}
@test "section 20: 未知 bootloader 直接 die" {
    assert_file_contains_literal arch-install '未知 bootloader: $BOOTLOADER'
}
@test "section 20: limine 仅支持 --distro cachyos" {
    assert_file_contains arch-install '--bootloader limine 仅支持 --distro cachyos'
}
@test "section 20: print_plan 输出 Bootloader 行" {
    assert_file_contains_literal arch-install 'Bootloader: $BOOTLOADER'
}
@test "section 20: limine 模式跳过 mkinitcpio -P" {
    assert_file_contains arch-install '跳过 mkinitcpio -P'
}
@test "section 20: ESP 大小按 bootloader 条件(limine 2GiB)" {
    assert_file_contains lib/disk.sh 'esp_size=2GiB'
    assert_file_contains_literal lib/disk.sh 'size=${esp_size},'
}
@test "section 20: install_bootloader 按 BOOTLOADER 分发" {
    assert_file_contains lib/disk.sh 'install_bootloader_limine ;;'
    assert_file_contains lib/disk.sh 'install_bootloader_systemd ;;'
}
@test "section 20: limine 先写 /etc/default/limine 再装包(hook 顺序敏感)" {
    assert_file_contains lib/disk.sh 'chroot_write_file /etc/default/limine'
}
@test "section 20: SKIP_UEFI=yes 防 efibootmgr 污染宿主 NVRAM" {
    assert_file_contains lib/disk.sh 'SKIP_UEFI=yes'
}
@test "section 20: limine ESP 路径指 /efi" {
    assert_file_contains lib/disk.sh 'ESP_PATH="/efi"'
}
@test "section 20: KERNEL_CMDLINE 显式写(防 /proc/cmdline 回落宿主参数)" {
    assert_file_contains_literal lib/disk.sh 'KERNEL_CMDLINE[default]+=rw root=UUID='
}
@test "section 20: limine 装包 limine + limine-mkinitcpio-hook" {
    assert_file_contains lib/disk.sh 'pacman_install limine limine-mkinitcpio-hook'
}
@test "section 20: 无参 limine-mkinitcpio 重建全部内核到 ESP" {
    assert_file_contains lib/disk.sh 'chroot_run limine-mkinitcpio'
}
@test "section 20: 删除 stale 的 /boot initramfs(stock hook 已被顶掉)" {
    assert_file_contains_literal lib/disk.sh 'rm -f "$MNT_DIR"/boot/initramfs-*.img'
}

# ============================================================
# section 21: alarm(aarch64) Arch Linux ARM 支持
# ============================================================

@test "section 21: distro/alarm.sh 存在" {
    [[ -f distro/alarm.sh ]]
}

@test "section 21: alarm 定义四函数契约" {
    assert_file_contains distro/alarm.sh '^distro_base_packages\(\)'
    assert_file_contains distro/alarm.sh '^distro_setup_repos\(\)'
    assert_file_contains distro/alarm.sh '^distro_kernel_packages\(\)'
    assert_file_contains distro/alarm.sh '^distro_post_install\(\)'
}

@test "section 21: alarm 定义 distro_host_preflight" {
    assert_file_contains distro/alarm.sh '^distro_host_preflight\(\)'
}

@test "section 21: alarm preflight 检查 binfmt qemu-aarch64" {
    assert_file_contains distro/alarm.sh 'binfmt_misc/qemu-aarch64'
}

@test "section 21: alarm preflight 检查 F flag" {
    assert_file_contains distro/alarm.sh 'flags:.*F'
}

@test "section 21: alarm 构建密钥指纹" {
    assert_file_contains distro/alarm.sh '68B3537F39A313B3E574D06777193F152BDBE6A6'
}

@test "section 21: alarm base_packages 显式含 archlinuxarm-keyring" {
    assert_file_contains distro/alarm.sh 'archlinuxarm-keyring'
}

@test "section 21: alarm base_packages 无 efifs(alarm 无此包)" {
    ! grep -qE 'echo .*efifs' distro/alarm.sh
}

@test "section 21: alarm 数据库不签名 DatabaseOptional" {
    assert_file_contains distro/alarm.sh 'Required DatabaseOptional'
}

@test "section 21: alarm 四仓库段 core/extra/alarm/aur" {
    assert_file_contains distro/alarm.sh '^\[alarm\]'
    assert_file_contains distro/alarm.sh '^\[aur\]'
}

@test "section 21: alarm 内核包 linux-aarch64" {
    assert_file_contains distro/alarm.sh 'KERNEL_PKG=linux-aarch64'
}

@test "section 21: alarm autodetect 备份恢复法" {
    assert_file_contains distro/alarm.sh 'mkinitcpio.conf.alarm-orig'
}

@test "section 21: alarm 不做 pacman-key --init(pacstrap -K 已做)" {
    ! grep -q 'pacman-key --init' distro/alarm.sh
}

@test "section 21: alarm 做 pacman-key --populate" {
    assert_file_contains distro/alarm.sh 'pacman-key --populate archlinuxarm'
}

@test "section 21: alarm dtb override 到 /efi/dtb/base" {
    assert_file_contains distro/alarm.sh '/efi/dtb/base'
}

@test "section 21: alarm 读 MY_ALARM_MIRROR" {
    assert_file_contains distro/alarm.sh 'MY_ALARM_MIRROR'
}

@test "section 21: alarm 无 multilib(aarch64 无此概念)" {
    ! grep -qi multilib distro/alarm.sh
}

@test "section 21: --distro 白名单含 alarm" {
    assert_file_contains arch-install 'DISTRO == alarm'
}

@test "section 21: alarm 强制 CPUTYPE=generic" {
    assert_file_contains arch-install 'CPUTYPE=generic'
}

@test "section 21: alarm 镜像末尾提示 dd 而非 qemu-x86" {
    assert_file_contains_literal arch-install 'alarm(aarch64)镜像'
}

@test "section 21: dry-run alarm" {
    ensure_dryrun_config
    ./arch-install --target /tmp/x.img --profile server --distro alarm --dry-run >/dev/null 2>&1
}

@test "section 21: alarm XBOOTLDR 用 FAT32(无 efifs)" {
    assert_file_contains lib/disk.sh 'mkfs.fat -n "Linux Boot"'
}

@test "section 21: alarm 引导项用 /Image(PE-stub;Image.gz 不可加载)" {
    assert_file_contains lib/disk.sh 'linux   /Image'
}

@test "section 21: alarm 引导项 initramfs-linux.img" {
    assert_file_contains lib/disk.sh 'initrd  /initramfs-linux.img'
}

@test "section 21: alarm 引导项标题 Arch Linux ARM" {
    assert_file_contains lib/disk.sh 'Arch Linux ARM'
}

@test "section 21: alarm 引导项无 add_efi_memmap(x86-only)" {
    ! awk '/linux   \/Image/,/^    else/' lib/disk.sh | grep -qE 'options.*add_efi_memmap'
}

@test "section 21: alarm 分支不写 fallback 条目(内核包名≠preset 名)" {
    ! awk '/linux   \/Image/,/^    else/' lib/disk.sh | grep -qE 'fallback[.]conf|initramfs-.*-fallback'
}

@test "section 21: 根分区 GUID 按架构(aarch64 = Linux root ARM-64)" {
    assert_file_contains lib/disk.sh 'B921B045-1DF0-41C3-AF44-4C6F280D3FAE'
}

@test "section 21: hardware turbostat 有 alarm 门禁(x86-only)" {
    assert_file_contains_literal modules/hardware.sh 'pkgs+=(turbostat)'
}

@test "section 21: hardware linux-tools-meta 保留(alarm 存在)" {
    assert_file_contains modules/hardware.sh 'linux-tools-meta'
}

@test "section 21: dev-tools opencode/shellcheck 有 alarm 门禁(alarm 缺包)" {
    assert_file_contains_literal modules/dev-tools.sh 'pkgs+=(opencode shellcheck)'
}

@test "section 21: dev-tools 批次数组不含 shellcheck(已移入门禁)" {
    ! grep -qE 'cmake shellcheck' modules/dev-tools.sh
}

@test "section 21: dev-tools biome 有 alarm 门禁(alarm 缺包)" {
    assert_file_contains modules/dev-tools.sh '|| pacman_install biome'
}

@test "section 21: dev-tools LSP 批不含 biome(已移入门禁)" {
    ! grep -qE 'uv biome' modules/dev-tools.sh
}

@test "section 21: cli-tools hwinfo/vi 有 alarm 门禁(alarm 缺包)" {
    assert_file_contains modules/cli-tools.sh '|| pacman_install hwinfo vi'
}

@test "section 21: cli-tools 大列表不含 hwinfo/vi(已移入门禁)" {
    ! grep -qE 'hwdata hwinfo' modules/cli-tools.sh
    ! grep -qE 'at vi bat-extras' modules/cli-tools.sh
}

@test "section 21: dev-tools LSP/formatter 保留(alarm 存在)" {
    assert_file_contains modules/dev-tools.sh 'bash-language-server'
    assert_file_contains modules/dev-tools.sh 'biome'
    assert_file_contains modules/dev-tools.sh 'rust-analyzer'
}

@test "section 21: pacman mirrorlist 四模式跳过 alarm" {
    assert_file_contains modules/pacman.sh 'DISTRO:-arch} != alarm'
}

@test "section 21: pacman_install 在 alarm 下传 --disable-sandbox(qemu-user 无 Landlock)" {
    assert_file_contains lib/chroot.sh 'DISTRO:-arch} == alarm.*&& sandbox'
}

@test "section 21: alarm 的 pacman -Syu 带 --disable-sandbox(同上)" {
    assert_file_contains distro/alarm.sh 'pacman -Syu --noconfirm --disable-sandbox'
}

@test "section 21: alarm 构建期 DownloadUser 注释掉(qemu-user 沙箱必死的系统性规避)" {
    assert_file_contains distro/alarm.sh '^#DownloadUser = alpm'
}

@test "section 21: alarm post_install 恢复 DownloadUser(真机 Landlock 正常)" {
    assert_file_contains_literal distro/alarm.sh 's/^#DownloadUser = alpm/DownloadUser = alpm/'
}

@test "section 21: base.sh pacstrap 后注释出厂 conf 的 DownloadUser(alarm;覆盖 base 模块窗口)" {
    assert_file_contains_literal modules/base.sh 's/^DownloadUser = alpm/#DownloadUser = alpm/'
}

@test "section 21: alarm 先装 mkinitcpio 再改 conf(内核依赖时序)" {
    assert_file_contains distro/alarm.sh 'pacman_install mkinitcpio'
}

@test "section 21: devices 模板含 alarm 示例" {
    assert_file_contains devices/example.sh 'DISTRO=alarm'
}

@test "section 21: AGENTS 目录结构含 distro/alarm.sh" {
    assert_file_contains AGENTS.md 'distro/alarm\.sh'
}

# ---- section 22: btrfs 根默认月度 scrub ----
@test "section 22: filesystems 启用 btrfs-scrub@-.timer" {
    assert_file_contains_literal modules/filesystems.sh 'chroot_enable btrfs-scrub@-.timer'
}

@test "section 22: scrub 仅 btrfs 根(复用 root_fstype 守卫)" {
    assert_file_contains_literal modules/filesystems.sh 'fstype=$(root_fstype)'
    assert_file_contains_literal modules/filesystems.sh '[[ $fstype == btrfs ]]'
}

@test "section 22: scrub 不得无条件 enable(非 btrfs 走 else 分支)" {
    assert_file_contains_literal modules/filesystems.sh '跳过 btrfs-scrub@-.timer'
}

@test "section 22: lib/disk.sh 提供 root_fstype 助手" {
    assert_file_contains lib/disk.sh '^root_fstype\(\) \{'
}

@test "section 22: root_fstype 吃掉 findmnt 的 exit 1(set -e 安全)" {
    assert_file_contains_literal lib/disk.sh 'findmnt --noheadings --output FSTYPE --target "$MNT_DIR" 2>/dev/null || true'
}

@test "section 22: btrfs_nocow_dir 复用 root_fstype(不再内联 findmnt)" {
    assert_file_contains_literal lib/disk.sh 'fstype=$(root_fstype)'
    assert_file_not_contains_literal lib/disk.sh 'fstype=$(findmnt --noheadings --output FSTYPE --target "$MNT_DIR" 2>/dev/null) || return 0'
}

# ---- section 23: hardware cpupower 配置文件路径与大写变量(cpupower 7.x)----
@test "section 23: cpupower 写入 /etc/default/cpupower-service.conf" {
    assert_file_contains_literal modules/hardware.sh 'chroot_write_file /etc/default/cpupower-service.conf'
}

@test "section 23: cpupower 使用大写 GOVERNOR=performance" {
    assert_file_contains_literal modules/hardware.sh 'GOVERNOR=performance'
}

@test "section 23: 不再写旧路径 /etc/default/cpupower 或旧小写变量" {
    assert_line_no_match modules/hardware.sh '^chroot_write_file /etc/default/cpupower$'
    assert_line_no_match modules/hardware.sh '^governor='
}

@test "section 23: 不硬写 EPP=(防 acpi-cpufreq 等非 EPP 机器 cpupower set -e 失败)" {
    assert_line_no_match modules/hardware.sh '^EPP='
}

# ---- section 24: network-networkd 只对物理以太网卡 DHCP,排除 veth/虚拟接口 ----
@test "section 24: 00-dhcp.network 的 [Match] 为 Type=ether + Kind 负向排除(非裸 Type=ether)" {
    local block
    block=$(sed -n '/00-dhcp\.network /,/^EOF$/p' modules/network-networkd.sh)
    grep -qF $'Type=ether\nKind=!veth netkit macvlan macvtap tap dummy bridge bond vlan' <<<"$block"
}

@test "section 24: 00-ether.link 的 [Match] 同样排除虚拟接口(防往 cali 刷 ring buffer/WoL)" {
    local block
    block=$(sed -n '/00-ether\.link /,/^EOF$/p' modules/network-networkd.sh)
    grep -qF $'Type=ether\nKind=!veth netkit macvlan macvtap tap dummy bridge bond vlan' <<<"$block"
}

@test "section 24: Kind= 的 ! 只出现在行首一次(systemd 会补到后续每个词,重复 ! 变成 !!xxx 失效)" {
    assert_line_no_match modules/network-networkd.sh '^Kind=[^ ]+ .*!'
}

@test "section 24: Kind= 排除覆盖 veth(Calico cali*)及常见虚拟链路类型" {
    local kline
    kline=$(grep -m1 '^Kind=' modules/network-networkd.sh)
    kline=${kline#Kind=}
    local k
    for k in '!veth' 'netkit' 'macvlan' 'macvtap' 'tap' 'dummy' 'bridge' 'bond' 'vlan'; do
        [[ " $kline " == *" $k "* ]]
    done
}

@test "section 24: 不硬编码接口名(无 Name= 匹配,靠 Kind/Type 通用匹配)且保留 DHCP=yes" {
    assert_line_no_match modules/network-networkd.sh '^Name='
    assert_file_contains_literal modules/network-networkd.sh 'DHCP=yes'
}
