#!/usr/bin/env bash
# modules/hardware.sh — 硬件驱动/传感器/电源管理(VPS 用 --skip-modules hardware 跳过)
# enable 服务:irqbalance、smartd、cpupower、fstrim.timer

mod_install() {
    # turbostat 是 x86-only(Intel/AMD PMU,alarm 包页 404),alarm(aarch64)跳过;
    # linux-tools-meta 在 alarm 存在(2026-09-01 实测 200),保留
    local pkgs=(lm_sensors linux-tools-meta htop hwloc
        smartmontools nvme-cli dmidecode cpupower irqbalance)
    [[ ${DISTRO:-arch} == alarm ]] || pkgs+=(turbostat)
    pacman_install "${pkgs[@]}"
    # CPU 调度器:性能优先(桌面/服务器;笔记本省电需求请改 powersave)
    # cpupower 7.x 的 cpupower.service 读 /etc/default/cpupower-service.conf(大写变量
    # EnvironmentFile);旧路径 /etc/default/cpupower 小写 governor 不被读取(实测 service
    # 空跑退出 0,机器停留在默认 powersave/schedutil)。只写 GOVERNOR 不写 EPP:amd-pstate-epp
    # 在 GOVERNOR=performance 下会同步把 EPP 置为 performance,而硬写 EPP 会让非 EPP 平台
    # (Zen+ 2700X 等 acpi-cpufreq 机器)执行 cpupower set -e 失败导致 cpupower.service 非零退出。
    chroot_write_file /etc/default/cpupower-service.conf <<'EOF'
GOVERNOR=performance
EOF
    chroot_enable irqbalance.service smartd.service cpupower.service fstrim.timer
}
