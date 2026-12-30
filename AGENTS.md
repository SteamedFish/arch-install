# AGENTS.md — arch-install

个人 Arch/CachyOS 安装器。模块化 bash。设计:`docs/plans/2026-07-28-arch-install-design.md`,
执行计划:`docs/plans/2026-07-28-arch-install-plan.md`。

## 目录结构

```
arch-install          主入口:参数解析、流程编排、cleanup trap
lib/common.sh         日志(log/info/warn/die)、check_deps、工具函数
lib/disk.sh           目标识别(物理盘/镜像)、占用检查、分区、格式化、挂载、losetup
lib/chroot.sh         arch-chroot 封装:chroot_run、pacman_install(含 pacman -Sc)、
                      chroot_write_file、chroot_enable
lib/modules.sh        模块加载、requires 闭包、conflicts 校验、拓扑排序(mod_before)
distro/arch.sh        distro_base_packages/setup_repos/kernel_packages/post_install
distro/cachyos.sh     CachyOS 实现:keyring、v3/v4/znver4 检测、内核变体
distro/alarm.sh       Arch Linux ARM(aarch64)实现:binfmt 宿主预检、bootstrap
                      pacman.conf、linux-aarch64、DTB 拷 ESP
modules/*.sh          功能模块,接口见 plan 文档
profiles/*.conf       MODULES=(...) 预设(server.conf desktop.conf)
config/config.example.sh  tracked 模板(全部 MY_* 变量)
config/config.sh      gitignored 用户配置
config/hooks.example.sh   tracked 钩子模板
config/hooks.sh       gitignored 私活逻辑
devices/example.sh    tracked 设备模板;devices/*.sh gitignored(--device NAME
                      固化设备级 CLI 默认值与 MY_* 变量,
                      叠加:内置默认→config.sh→设备文件→CLI)
tests/                bats 测试(test_helper.bash + 9 个 *.bats;syntax/module_contract/
                      profile_contract/hard_constraints/resolver/dryrun/feature_specifics/
                      devices/firewall);运行:bats tests/(需 bats 包,已装在 [extra])
docs/plans/           设计与计划文档
```

## 硬约定

- 模块内禁止硬编码个人信息;只读 `MY_*`,为空则 skip
- 同一功能的装包/配置/enable 必须在同一模块文件内
- 安装顺序敏感处必须注释原因(pacman 字母序坑)
- `pacman_install` 后自动 `pacman -Sc`(镜像空间保护)
- 新功能同步更新:本文件、README、CHANGELOG

## 运维安全红线:loop 镜像 chroot 定制(2026-09-11 事故实录)

对 loop 挂载的镜像 rootfs 做 chroot 定制时,一次操作事故把**宿主机**的
/dev/pts、cgroup2 等 13 个关键挂载全部卸载,导致新 SSH 会话无法分配 PTY、
systemd 无法创建 cgroup(所有 service 启动失败)。两条红线与恢复顺序如下。

**红线 1:卸载完成之前绝不 rm**

- 对任何目录 `rm -rf` 前,先 `findmnt <路径>` 确认没有挂载(含 bind 与递归挂载)。
  事故中对仍挂着 chroot 树的目录跑 rm,虽然因属主权限大部分失败,但 bind 进来的
  宿主 /run/user/1000 内容被删,用户 session 损坏。
- 顺序必须是:umount(递归+lazy)→ `findmnt` 确认无输出 → 才 rm。

**红线 2:rbind 进 chroot 的宿主挂载,卸载事件会传播回宿主**

- systemd 的 /dev、/proc、/sys、/run 都是 **shared propagation**:
  `mount --rbind /dev $chroot/dev` 之后再对其 `umount -R`,卸载会**传播到宿主**。
  本次事故链:rbind /dev、/proc、/sys、/run → 拆除时 umount -R → 宿主失去
  devpts/shm/mqueue/hugepages/cgroup2/debugfs/tracefs/configfs/bpf/securityfs/
  pstore/efivarss(fusectl 也在列)。
- 正确姿势:
  - /run 用独立 tmpfs(`mount -t tmpfs tmpfs $chroot/run`),不 rbind 宿主 /run
    (会把 /run/user/* 会话目录带进 chroot,rm 时殃及宿主 session);
  - /proc、/sys 用新挂载(`mount -t proc proc ...`),不 rbind;
  - 必须 rbind 的(/dev):挂载后立刻 `mount --make-rslave $chroot/dev` 切断传播;
  - 拆除用 `umount -R -l`:chroot 刚退出时子进程仍持有 /dev 引用,立即 umount 会 EBUSY。
- **事故恢复顺序**:先 cgroup2(`mount -t cgroup2 none /sys/fs/cgroup`,
  否则 systemd 建不了 cgroup、一切 service 操作失败),再 devpts
  (`gid=5,mode=620,ptmxmode=666`,否则 sshd openpty 失败),其余
  mqueue/hugepages/shm/bpf/securityfs/pstore/efivarfs/debugfs/tracefs/configfs
  用 `systemctl start <unit>.mount` 或手工 mount。拿不准就挑无人时段重启。

**同类技术坑(本仓库 bash 脚本同样适用)**

- `findmnt` 无结果时 **exit 1**;在 `set -e` + pipefail 下会静默杀掉整条管道
  (本次事故脚本"无声退出"的根因之一)。
- `pkill -f` 的模式会匹配到执行 pkill 的 bash 包装进程自身(其命令行含同样
  字符串),用 `[x]` 字符类技巧规避。
- `losetup -Pf` 的分区节点由 udev 异步创建,立即 mount 会 "Can't lookup blockdev",
  需轮询等待 `${LOOP}p1` 出现。
- 跨架构 chroot(如 x86 宿主挂 aarch64 rootfs)需要用户态模拟时,新发行版的包管理器
  沙箱(Landlock/user namespace)在模拟器下会失败,需关掉沙箱;binfmt_misc 注册
  随重启失效,要按需重建。

## TODO

- [x] 核心骨架(lib + 主入口)
- [x] distro/arch + distro/cachyos
- [x] 全部模块(24 个)
- [x] profiles + config 模板
- [x] README × 2
- [x] 镜像端到端 qemu 验证(OVMF+NVMe 仿真,SSH 全链路实测通过)
- [x] 默认启用 auditd.service(2026-07-31)
- [ ] anything-sync-daemon(原脚本 TODO,待定)

## CHANGELOG

- 2026-12-30:network-networkd 只对物理以太网卡做 DHCP 与 `.link` 调优,
  排除 Calico `cali*` 等虚拟接口。原 `00-dhcp.network` 与 `00-ether.link`
  均只写 `[Match] Type=ether`——但 veth 无 udev `DEVTYPE`,`Type=` 回落到
  `ARPHRD_ETHER` 也得 `ether`(networkd v263 源码 `netif-util.c` 的
  `net_get_type_string()` + 实测),导致 networkd 在 Calico `cali*` 上
  Link UP、跑 DHCP 卡在 `configuring` 干扰容器网络,udev 同时往 `cali`/
  `dummy`/`macvlan` 刷 ring buffer/WoL 报 "Operation not supported"
  (Calico 节点实机 networkd/udev 日志实锤)。不硬编码接口名(安装时无法
  预知 eth0/enp3s0),改为 `Type=ether` 加 `Kind=` 全负向列表:
  `Kind=!veth netkit macvlan macvtap tap dummy bridge bond vlan`。
  原理:`Kind=` 匹配 netlink `IFLA_INFO_KIND`,物理网卡 `link->kind` 为
  NULL 恒过;全负向列表(`has_positive_rule=false`)对列出的虚拟 kind
  一律排除。bridge/bond/vlan 本就有 `DEVTYPE`(对应 `Type=bridge` 等),
  写进 `Kind` 排除仅作纵深防御。**关键语法坑(源码+真进程实测)**:
  systemd `config_parse_match_strv()` 只在行首解析一次 `!` 并补到后面
  每个词前——必须写 `Kind=!veth netkit ...`(`!` 仅一次),写成
  `Kind=!veth !netkit` 会把后者解析成 `"!!netkit"` 永不命中!
  已用私有 mount+net namespace 跑真实 `systemd-udevd`+`systemd-networkd`
  红绿对照验证:旧规则下 veth/dummy/macvlan 全部 `configuring` 且套用
  `00-ether.link`,新规则下全部 `unmanaged` 且回 `99-default.link`;
  WiFi(`Type=wlan`)行为不变,多物理口配合既有 wait-online `--any`。
  同步 README.md / README.zh-CN.md;tests/feature_specifics.bats +5
  (section 24,含禁止重复 `!` 与禁止硬编码 `Name=` 断言;全量 472 项全过)。
- 2026-12-30:hardware 模块 CPU 性能调度修复配置文件路径与变量名。原写
  `/etc/default/cpupower`(`governor='performance'` 小写),而 cpupower 7.x
  的 `cpupower.service` 读的是 `/etc/default/cpupower-service.conf`
  (`EnvironmentFile` 大写 `GOVERNOR`/`EPP`)——结果 service 空跑退出 0、
  enable 也正常,但机器实际停在默认调频策略(amd-pstate-epp 上为
  `powersave`+`balance_performance`,acpi-cpufreq 上为 `schedutil`;在新装
  R5-6600H 机器与存量 aimax395/hp845g11/2700x/aoostar 上实测均如此)。
  改为写 `/etc/default/cpupower-service.conf` 含 `GOVERNOR=performance`,
  刻意不写 `EPP=`:amd-pstate-epp 在 `GOVERNOR=performance` 下会自动把 EPP
  联动设为 `performance`,而硬写 `EPP=` 会让非 EPP 平台(acpi-cpufreq/cpufreq-dt)
  的 `cpupower set -e` 非零退出、导致 `cpupower.service` 启动失败。
  tests/feature_specifics.bats +4(section 23;全量 467 项全过)。
- 2026-11-01:filesystems 模块默认启用 `btrfs-scrub@-.timer`(仅 btrfs 根)。
  单元随 btrfs-progs 装进目标系统(`OnCalendar=monthly` + `RandomizedDelaySec=1w`
  + `Persistent=true`),装包与 enable 同模块,符合硬约定;非 btrfs 根走 else
  分支 info 跳过。注意 `Persistent=true` 且镜像内无 stamp 文件 → **首启立即补跑
  一次 scrub**(systemd.timer:上次触发时间未知时立刻触发),正好校验刚 dd 的
  介质;Nice=19/idle IO,不影响交互。lib/disk.sh 抽出 `root_fstype()` 助手
  (内部 `|| true`,吃掉 findmnt 无匹配时的 exit 1——set -e 下的经典坑,见本文件
  「运维安全红线」),`btrfs_nocow_dir` 改为复用,不再内联 findmnt。
  tests/feature_specifics.bats +6(section 22;全量 463 项全过)。
- 2026-10-23:dev-tools 新增 tree-sitter-cli([extra] 官方包)——nvim
  编译/校验 treesitter parser 需要它,随 neovim 同行安装。
  tests/feature_specifics.bats +1。
- 2026-10-23:network-networkd 的 resolv.conf symlink 改宿主侧操作。原
  `chroot_run ln -sf … /etc/resolv.conf` 在真实构建中必败:arch-chroot 会把
  宿主 /etc/resolv.conf bind 进 chroot,chroot 内替换它报
  "ln: failed to create symbolic link '/etc/resolv.conf': Device or resource
  busy"(limine 镜像构建实测;9dccfa1 的修复只经静态断言与真机手工验证,
  从未走过 networkd 路径的完整构建——hp845g11 用 network-nm 不触发)。
  改为宿主侧 `ln -sf … "$MNT_DIR/etc/resolv.conf"`:bind 只存在于 chroot
  挂载命名空间,宿主侧 $MNT_DIR 下是底层占位文件可自由替换。
  tests/feature_specifics.bats +1 回归断言(禁 chroot_run ln 形态)。
- 2026-10-23:新增 `--bootloader systemd-boot|limine` 选项(默认 systemd-boot)。
  limine 模式仅限 `--distro cachyos`(limine / limine-mkinitcpio-hook 仅 [cachyos]
  仓库提供,Arch 侧 AUR-only,本仓库无 AUR helper)。调研依据:limine-mkinitcpio-hook
  1.40.0-1 包源码(USTC 镜像下载解包实测)。要点:
  - ESP 扩到 2G:limine 只读 FAT 系,内核+initramfs 由 hook 复制到 ESP 的
    <machine-id>/<kernel-pkg>/ 目录(BOOT_KERNEL_DIR),256MiB 不够;
    CachyOS 官方 calamares 同款 2G(lib/disk.sh partition_and_mount 的 esp_size)
  - `/etc/default/limine` 必须先于装包写好:80-limine-efi-deploy.hook 在 limine
    与 limine-mkinitcpio-hook 的 Install/Upgrade 的 PostTransaction 触发
    limine-install;SKIP_UEFI=yes 使其跳过 efibootmgr NVRAM 注册(chroot 里跑
    efibootmgr 会写构建宿主的 NVRAM——污染宿主)与 UEFI 检查,但仍部署
    EFI/limine/limine_x64.efi 与 EFI/BOOT/BOOTX64.EFI 兜底(ENABLE_LIMINE_FALLBACK=yes)
  - KERNEL_CMDLINE 必须显式:不设则回落 /etc/kernel/cmdline 再 /proc/cmdline,
    而 chroot 里 /proc/cmdline 是构建宿主的参数;`+=` 从空开始拼,忽略两个回落源
  - 装完 `chroot_run limine-mkinitcpio`(无参=rebuild 全部内核:mkinitcpio 生成
    → 复制到 ESP → limine-entry-tool 写 /efi/limine.conf 条目,自动 BLAKE2 校验);
    主入口的 `mkinitcpio -P` 在 limine 模式跳过(只会产出随即被删的 /boot initramfs)
  - 删除 stale 的 /boot/initramfs-*.img:内核初装时 stock mkinitcpio hook 已在
    /boot 建过 initramfs,装 limine-mkinitcpio-hook 后其
    /etc/pacman.d/hooks/90-mkinitcpio-install.hook 顶掉 stock hook,/boot 里的
    永不再更新——故 limine 镜像不可与 systemd-boot 条目混用
  - microcode 不需单独处理:mkinitcpio ≥42.2 默认 HOOKS 含 microcode,内嵌 early CPIO
  - TARGET_OS_NAME 显式写 "CachyOS":收尾 machine-id 被清空(dd 防撞),显式名字
    保证 limine-entry-tool 始终匹配本条目
  tests/feature_specifics.bats +17(section 20)、tests/dryrun.bats +1,全过。
- 2026-10-23:base genfstab 剔除宿主 swap 泄漏。modules/base.sh 的
  `genfstab -U` 会把宿主 /proc/swaps 的全部活动 swap 一并写进目标 fstab
  (实测:构建 hp845g11 镜像时宿主挂着 /swap/swapfile64,镜像 fstab 混入
  指向不存在文件的 swap 行,首启该 swap unit failed)。修复:genfstab 输出
  经 `awk '$3 != "swap"'` 过滤;目标自身 swapfile 本就由 mem-zswap 模块
  显式追加,不依赖 genfstab。tests/feature_specifics.bats +1(共 392 全过)。
  另:新增 devices/hp845g11.sh(gitignored)——HP EliteBook 845 G11
  (Ryzen 7 8840HS / Radeon 780M / 32G)桌面预设:cachyos + znver4 +
  标准 linux-cachyos 内核 + KDE + gpu-amd + gpgpu(ROCm)+ bluetooth +
  gui-apps + 32G swapfile(mem-zswap),镜像 64G;MY_CACHYOS_CDN 走 USTC
  (cdn77 在本网络被重置,keyring 包下载必需)。镜像构建验证:1277 包
  (plasma-desktop 6.8.1 / rocm 7.2.4 / linux-cachyos 7.3.0)、sddm/
  NetworkManager/bluetooth/sshd/auditd/nftables enabled、fstab growfs
  选项与 32G swapfile 就位、boot entry rootflags 正确。
- 2026-09-17:`modules/network-networkd.sh` 三件套修复 DNS——`disable
  systemd-resolved.service` 后**反向 enable** 它 `[Install] Also=` 段联动的
  `systemd-resolved-varlink.socket` + `systemd-resolved-monitor.socket`,并
  `ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf`。根因:
  systemd-resolved.service 的 [Install] 段含 `Also=…varlink.socket …monitor.socket`
  (systemd ≥ 254 实测),`systemctl disable` 通过 Also= 联动 socket 一起禁掉;
  此时 networkd 经 D-Bus 推 DNS 时无人接收,`/run/systemd/resolve/` 永不创建,
  `/etc/resolv.conf` 留 filesystem 包自带的空模板。修复后:service 仍 disabled
  (无持久进程),socket 由 D-Bus 按需拉起 resolved,resolved 写 stub-resolv.conf
  后退出,`/etc/resolv.conf` symlink 读到 nameserver。顺序敏感:disable 必须在
  enable 之前(否则 enable 会被 disable 联动再次禁掉)。opi5plus ARM 实测
  boot 后 `nslookup archlinux.org` 返回正确 A/AAAA。tests/feature_specifics.bats
  +5 项断言(行为 + 顺序):disable service、enable varlink、enable monitor、
  symlink stub-resolv.conf、disable 在 enable 之前。
- 2026-09-13:新增 `blikvm/btrfs-migrate.sh`——把在跑的 BliKVM v3(PiKVM
  v2-rpi4)系统从 stock 四分区(PIBOOT/PIPST/PIROOT/PIMSD 全 ext4)迁移为
  **单 btrfs 分区三 subvol**(ArchLinux=/、msd、pst,共享空闲空间)的 dd-able
  镜像,内容经 rsync(sudo)从 live 系统逐字节流式拷贝,非 fresh install。
  调研实证(详见 docs/blikvm/06-btrfs-migration.md):linux-rpi-pikvm 的
  CONFIG_BTRFS_FS=y(内置,不动 initramfs);kvmd 只靠 fstab 的
  X-kvmd.{otgmsd,pst}-* 选项定位 msd/pst(fstab.py,不看 fstype);btrfs 的
  ro/rw remount 是 superblock 级(本机实测),而 kvmd 的 MSD/PST 流程依赖
  remount → 安装 /usr/local/bin/blikvm-kvmd-remount(bind-remount,
  per-mount)+ sudoers.d/99_blikvm_remount + override.yaml 覆盖
  kvmd.msd.remount_cmd / pst.remount_cmd;致命雷:kvmd-bootconfig 首启
  (pikvm.txt 存在时)会对 X-kvmd.otgmsd 行 source 分区 parted+mkfs.ext4,
  新布局下即根分区——脚本显式删除/拒绝 pikvm.txt。其余:cmdline 加
  rootflags=subvol=ArchLinux(并 set-default 双保险)、msd chattr +C、
  fstab 两行改 btrfs subvol、12 项静态断言 + qemu chroot 真跑 kvmd -m。
  残留差异:手动 `ro` 会把整个 btrfs(含 msd/pst)翻 ro 直到 `rw`(在跑
  系统 cmdline 本就 rw 常开,无实际影响)。镜像做小(6G,数据 ~4.8G)+
  首启自动扩容:`blikvm-growfs.service` oneshot 把 p2 扩到卡尾
  (parted ---pretend-input-tty resizepart,注意 `-s` 仍会交互)+
  btrfs filesystem resize max,幂等;为此镜像内补装 btrfs-progs
  (唯一增量包)。dd 写入量 ~5 倍减少。
- 2026-09-02:alarm 缺失包门禁补全(hwinfo/vi/shellcheck/biome)。构建实挂在
  cli-tools 的 hwinfo(target not found)后,改打地鼠为全量审计:下载 alarm
  aarch64 core/extra/alarm/aur + archlinuxcn aarch64 五库包数据库本地比对
  server profile 全部 18 个模块的完整包清单。缺失集=cli-tools 的 hwinfo、vi
  (x86 中心包)+ dev-tools 的 shellcheck(haskell 栈 aarch64 未构建)、biome
  (此前"alarm 有 biome 2.3.14"的记录有误,包页与库均为 404);其余全部在仓
  (含 dool/cpufetch/lsd/esh/dysk/lesspipe/bat-extras/onefetch 等易疑项逐一
  核实)。门禁沿用 `[[ DISTRO == alarm ]] ||` 既有模式,同模块内独立
  pacman_install 调用,注释注明实测依据。修正 CHANGELOG 2026-08-30 与
  2026-09-01 条目中的 biome 归属描述。tests/run.sh +5(共 357;替换原 opencode 单项断言)。

- 2026-09-02:alarm 构建期 pacman 下载沙箱修复。qemu-user 不翻译
  Landlock/seccomp syscall,而 pacman 7.1 的下载沙箱由出厂 pacman.conf 的
  `DownloadUser = alpm` 触发 → chroot 内任何带下载的 pacman 调用在模拟下
  必失败("restricting filesystem access failed because Landlock is not
  supported by the kernel" + "switching to sandbox user 'alpm' failed";
  loop+btrfs chroot 最小复现双向验证:--disable-sandbox 或注释
  DownloadUser 即恢复)。修复:lib/chroot.sh pacman_install 与
  distro/alarm.sh 的 -Syu 在 DISTRO=alarm 时带 --disable-sandbox
  (CLI flag,不写入目标配置);alarm 覆写的 /etc/pacman.conf 显式保留
  DownloadUser = alpm 与出厂对齐(真机 aarch64 原生内核有 Landlock,
  沙箱正常)。x86 原生 chroot 不受影响;CHROOT_EMULATE(v2 建 v3)大概率
  同病,该路径未实测,留注释不动。tests/run.sh +3(共 348)。
- 2026-09-02:同问题第二轮:第一次修复只加了 CLI flag,漏了
  modules/pacman.sh:62 archlinuxcn 的直连 `pacman -Syu`(不经过
  pacman_install)→ 补系统性修复:base.sh 在 pacstrap 后即注释出厂 conf
  的 DownloadUser(alarm 分支),alarm.sh 覆写 conf 同保持注释,
  distro_post_install 恢复为出厂生效值并带验证(同 autodetect 的
  安装期临时移除模式)。另确认 alarm 的 keyring 包装包时自带
  pacman-key --populate .install 钩子(archlinux.gpg×5 +
  archlinuxarm.gpg×1 lsign),distro_setup_repos 的 --populate 为幂等
  防御保留。tests/run.sh +3(共 352)。
- 2026-09-01:新增 distro/alarm.sh,Arch Linux ARM(aarch64)支持;目标
  RK3588/Orange Pi 5 Plus(SPI 刷 edk2-rk3588 UEFI 固件;镜像构建与真机
  启动验证为后续任务),设计文档
  docs/superpowers/specs/2026-09-01-archlinuxarm-support-design.md。要点:
  1) 跨架构 bootstrap:宿主装 qemu-user-static + qemu-user-static-binfmt,
     distro_host_preflight 检查 binfmt_misc/qemu-aarch64 已注册、enabled、带 F
     (fix_binary)flag,否则动磁盘前 die;alarm 构建密钥
     68B3537F39A313B3E574D06777193F152BDBE6A6 在 pacstrap 前 recv+lsign 进
     宿主 pacman keyring(对宿主的持久修改);pacstrap 用 .tmp/pacstrap/ 下
     生成的 bootstrap pacman.conf(PACSTRAP_CONF,-C/-M;-K 保留,不做
     pacman-key --init)
  2) distro_setup_repos:MY_ALARM_MIRROR(空=GeoDNS 默认
     mirror.archlinuxarm.org,值含 $arch/$repo 占位符)、alarm 数据库
     SigLevel 修正为 Required DatabaseOptional(库不签名)、chroot 内
     pacman-key --populate archlinuxarm
  3) 内核 linux-aarch64;mkinitcpio autodetect 安装期临时移除(qemu-user 下
     读到的是宿主 x86_64 /sys,autodetect 结果不可信),post_install 恢复
  4) DTB 拷 ESP /efi/dtb/base/(edk2-rk3588 从该路径取 DTB)
  5) lib/disk.sh 按架构分支:根分区 GUID B921B045(ARM-64 DPS);alarm 无
     efifs 包,XBOOTLDR 用 FAT32(x86 仍 ext4);引导条目 /Image +
     initramfs-linux.img,标题 Arch Linux ARM,无 add_efi_memmap(x86-only)、
     不写 fallback 条目(内核包名≠preset 名)
  6) 模块门禁:hardware 的 turbostat、dev-tools 的 opencode/shellcheck/biome、
     cli-tools 的 hwinfo/vi 在 alarm 跳过(alarm 各仓库 + archlinuxcn aarch64
     均无,包数据库比对确认),pacman 模块 mirrorlist 四模式跳过 alarm
  7) config/config.example.sh 加 MY_ALARM_MIRROR;devices/example.sh 加 alarm
     预设示例(RK3588:zram 内存方案 + ttyS2 串口 console)
  alarm 当前仅适配 server profile,desktop 未实测。tests/run.sh 共 344 项全过
  (本节含文档同步新增 2 项)。

- 2026-09-08:测试框架迁移 bats。`tests/run.sh`(纯 bash 自测,304 项)替换为
  bats 测试套件:`tests/test_helper.bash`(共享 helpers:assert_file_contains/
  contains_literal/word_in_file/dirs_no_match 等)+ 9 个 *.bats(
  syntax/module_contract/profile_contract/hard_constraints/resolver/dryrun/
  feature_specifics/devices/firewall)。运行:`bats tests/`(bats 由
  dev-tools 模块装在 [extra])。原 `check "msg" "cmd"` 一一映射为 `@test`,
  失败精确定位到单断言;mod_requires/conflicts/before 三函数 105 引用
  拆为单断言(原是循环展开,失败时被后续掩盖)。section 7 的 pacman_install
  行匹配改用 `grep -qF`(字面)防 `pkgs+=(swaylock)`/`chattr +C`/括号等
  正则元字符误命中。dryrun/devices 测试 setup 临时建 config/config.sh,
  teardown 视情况清理(已有私活 config.sh 保留)。共 385 测试,全过;
  shellcheck 对 helpers 零新增告警。
- 2026-09-08:dev-tools 新增 `bats`(Bash Automated Testing System,[extra]
  1.14.0-1,依赖 bash/coreutils/ncurses/parallel 全已在装,无冲突)。
  字母序插入 LSP/formatter 批(bash-language-server 与
  lua-language-server 之间);tests/run.sh +1(共 304)。
- 2026-08-30:dev-tools 分类重排 + 补 opencode 内置 LSP/formatter 工具。
  分类重排(参照设计文档 §3.2 模块表):yadm 是无条件装,归 base.sh
  (secrets 三档 copy/firstboot/keyfile 都依赖 yadm clone,原来只在
  keyfile 分支装是缺陷——copy/firstboot 模式的 hooks 用 yadm 会缺包;
  keyfile 分支改只补 git-crypt);pass/passff-host/git-crypt 归
  security.sh(设计文档原话:security = pass/git-crypt/gnupg 相关);
  dev-tools 发现 shfmt 与 cli-tools 重复,dev-tools 侧移除
  (cli-tools 历史归属,设计文档 dev-tools 行本就含 shfmt=重复,保留 cli-tools)。
  新增 opencode 内置 LSP/formatter 支持工具(选型依据:
  opencode.ai/docs/lsp + /formatters 工具清单,逐包 pacman 核对官方仓库
  core/extra 可用性)。覆盖 shell/bash/lua/python/yaml 生态、轻量不拖
  语言运行时的 8 个——shfmt(经查 cli-tools 已含,dev-tools 不再加)、
  bash-language-server、lua-language-server、ruff(python linter+formatter,
  Rust 实现,与 python-black 互补)、uv(python 包管理,pip 替代)、biome
  (js/ts/json linter+formatter,Rust 单二进制)、yaml-language-server、
  pyright(python LSP,官方 extra 上下文确认存在);另按用户指定补 gopls
  (→go)与 rust-analyzer(→rust-src)两个带语言工具链的 LSP。已排除:
  typescript/ts-ls(zig/zls/dart/deno/gleam 等语言运行时)terraform(113MB)
  haskell-language-server/julia/ktlint/dfmt;AUR-only 不装(clojure-lsp、
  elixir-ls、kotlin-language-server、nixd、nixfmt*、ocaml-lsp/ocamlformat/
  ormolu、oxlint extra 已下架、prettier、rubocop、standardrb、pint;
  jdtls/terraform-ls 仅 archlinuxcn;clangd/clang-format 无独立包含在
  clang 内)。dev-tools 按两批 pacman_install 组织(git 生态/编辑器 +
  LSP/formatter),第二批注释指向此 CHANGELOG。tests/run.sh +9(当时记 303;
  2026-09-01 alarm 落地后实测共 342):
  新增 dev-tools 反向断言(yadm/git-crypt/pass/passff-host/shfmt 不属于
  dev-tools)+ security/base 归属断言,全过。
- 2026-08-28:btrfs NOCOW 推广到 audit/libvirt 目录。setup_journal_nocow
  重构为通用助手 btrfs_nocow_dir <路径>(fstype 守卫 + mkdir + chattr +C,
  逻辑不变)。modules/auditd.sh 对 /var/log/audit、modules/virt.sh 对
  /var/lib/libvirt/images 各加一行调用(装包/配置/enable 同模块硬约定)。
  选型依据:对照全模块包装清单逐一排查 Arch Wiki btrfs 页 NOCOW 场景——
  数据库类(postgres/mysql/redis/mongodb)无模块安装跳过;docker/podman
  跳过(btrfs 存储驱动的分层机制依赖 CoW 快照,NOCOW 反而有害);
  /var/lib/machines 无 nspawn 使用且 machined 自身会设 +C;flatpak 为
  write-once OSTree 硬链仓、systemd-coredump 为 write-once,CoW 不受益。
  tests/run.sh 改写 2 项(描述与断言名)+ 新增 2 项(共 283)。
- 2026-08-28:btrfs journal NOCOW。lib/disk.sh 新增 setup_journal_nocow():
  findmnt 检测根文件系统类型,仅 btrfs 时 mkdir --parents + chattr +C
  /var/log/journal——高频追加/rotate 的 journal 文件在 COW 下碎片化严重,
  Arch Wiki btrfs 页推荐;目录属性由之后创建的文件继承(对既有文件无效,
  安装时目录尚为空正合适),目录不存在时先创建,首启 systemd-tmpfiles 的
  d 行会把属主/权限修正为 root:systemd-journal 2755(tmpfiles.d(5):目录
  已存在时调整 ownership/mode)。主入口在 random-seed 清理后调用,非 btrfs
  自动跳过(本仓根始终 btrfs,守卫为通用性保留)。tests/run.sh +3。
- 2026-08-24:desktop-niri 的原生 swaylock 改为仅非 cachyos 安装。根因:CachyOS
  [cachyos] 库 cachyos-niri-settings(1.0.0-5)硬依赖 swaylock-effects-git
  (provides/conflicts swaylock)与 swaylock-fancy-git,模块原先无条件装的原生
  swaylock 与之冲突,pacman "unresolvable package conflicts" 三次重试后构建失败
  (hx370 niri 镜像实测踩坑;此前 KDE 构建未走该包故未暴露)。修复:mod_install
  包列表收进数组,DISTRO!=cachyos 才 pkgs+=(swaylock);cachyos 锁屏由
  cachyos-niri-settings 拉入的 swaylock-effects-git 提供(niri 的 swaylock
  optdep 命中其虚拟提供),swayidle/qt6-multimedia-ffmpeg 等其余包不变。
  tests/run.sh +3(共 278 全过):条件分支存在、旧无条件写法反向断言、
  cachyos-niri-settings 装包断言。shellcheck 对改动零新增告警。

- 2026-08-23:firewall 模块迁移 nftables(Arch 原生)。modules/firewall.sh 改为
  pacman_install nftables(装包收归模块内,符合"装包/配置/enable 同模块")+
  写 `/etc/nftables.conf` + enable `nftables.service`(ExecStart=nft -f
  /etc/nftables.conf,wiki 标准开机加载,不再用 iptables/ip6tables.service)。
  配置从原 iptables.rules/ip6tables.rules 两份合并为单一 inet filter 表统一
  v4/v6,规则语义一一对应:iifname "lo"(原 127/8+::1)、ct state
  established,related(原 -m state RELATED,ESTABLISHED)、meta l4proto
  icmp/ipv6-icmp(ICMPv6 全放行保 NDP 邻居发现)、v4 私网三段
  {10/8,172.16/12,192.168/16}+v6 ULA fc00::/7、tcp dport MY_SSH_PORT(空则 22,
  与 ssh 模块一致);input policy drop(原末行 -A INPUT -j DROP),forward/
  output policy accept 不变;头部 flush ruleset 保证 service 重启幂等。
  iptables-nft 留在 distro_base_packages 并补注释(docker 运行时调 iptables
  命令建 NAT 链,xtables 兼容层落 ip 族表与本 inet 表互不干扰;移除则后装
  docker 时 pacman 按字母序挑 provider)。生成配置经本机 nft --check 实际解析
  通过。tests/run.sh +11(全过),shellcheck 对改动零新增告警。
- 2026-08-23:zram 路径补全(mem-zram 全路径 + mem-zswap 的 MY_SWAP_SIZE=0
  回退分支,两处同款)。1) tmpfiles.d 写 `/etc/tmpfiles.d/zswap-off.conf` 关
  zswap——Arch 出厂 CONFIG_ZSWAP_DEFAULT_ON=y(config.x86_64 实拉核实),
  zswap 会拦截换出页压进自己的池、池满才写到后端(zram),形成双重压缩链
  白费 CPU,Arch Wiki Zram 页明确要求纯 zram 场景禁用;内建参数只能走
  tmpfiles.d(既有结论),两模块互斥保证与 mem-zswap 的 zswap.conf 不同时
  存在。2) 写 `/etc/sysctl.d/70-zram.conf` 五键:swappiness=180、
  watermark_boost_factor=0、watermark_scale_factor=125、page-cluster=0
  (Arch Wiki "Optimizing swap on zram",Pop!_OS/r/Fedora 基准同值)+
  vfs_cache_pressure=50(用户指定,CachyOS cachyos-settings 同值)。
  CachyOS 分支与 cachyos-settings 并存时本文件词序在后、重复键以这里为准;
  真实启用 zswap 的路径不受影响(70-zswap.conf 仅 page-cluster=0)。
  tests/run.sh +7(共 264)。
- 2026-08-23:sysctl 审查修正三项(全面 review 后,外部事实均经源头核实)。
  1) 删 `vm.mmap_rnd_bits=32`/`mmap_rnd_compat_bits=16`(曾顶格):Arch 出厂
  即 28/8(6.7 曾升 32 后回退,config.x86_64 现值核实),顶格 32 破坏 LLVM
  sanitizers——TSan 只支持 ≤30 bits、ASan/LSan 需 LLVM≥17、MSan≥18.1.3
  (google/sanitizers#1614/#1716、llvm-project#78354),+4 bit 熵不值。
  2) `rmem/wmem_default` 8388608→262144:default 是每个新 socket 的内存计账
  起点(UDP 创建即分配),8M default 放大桌面 UDP 场景 ~40×;max 保持 512MiB
  供 autotuning/高 BDP。3) zswap 协同:mem-zswap 在真实启用 zswap 路径写
  `/etc/sysctl.d/70-zswap.conf` 设 `vm.page-cluster = 0`(swap 预读与按页压缩
  缓存相抵,内核文档/Arch Wiki 推荐;与 CachyOS 分支 cachyos-settings 同值,
  Arch 分支由此补齐);MY_SWAP_SIZE=0 回退 zram 分支不写(zram 受益但超出本次
  范围)。tests/run.sh +7(共 257)。
- 2026-08-23:modules/sysctl.sh 新增 ARP 行为修正四条:`all/default.arp_ignore=1`
  + `all/default.arp_announce=2`。场景:多接口机器——桌面 eth+wlan 同网段
  (默认 arp_ignore=0 任意口替本机所有 IP 应答 → ARP flux/MAC flapping)、
  软路由多网段或 bridge(WAN IP 的 ARP 应答泄漏到 LAN;ARP 请求 sender
  地址可跨网段污染)。all 管现有接口、default 管之后创建的接口,语义不同
  都需设;不设 lo.*(VIP 挂 lo 的 LVS-DR/VRRP 配方,本仓库无此场景)。
  tests/run.sh +5(共 250)。
- 2026-08-23:跨等级构建预检:显式 `--cachyos-repo` 高于宿主能力时动磁盘前直接
  die(不再尝试模拟后中途 SIGILL)。定论:x86-64-v4/znver4 含 AVX-512,qemu
  TCG 至今未实现(qemu#2878,用户态/系统模式同源;-cpu
  max/Skylake-Server/Cooperlake/SapphireRapids 实测全 SIGILL),任何模拟路径
  不可行;binfmt_misc 路线另死于一处——x86-64 宿主注册 x86-64 规则会让解释器
  匹配自身→内核递归解释→ELOOP。实现:`_cachyos_host_level`(ld.so supported
  标记 / gcc -march=znver4 探测)与 `_cachyos_level_rank`(generic<v3<v4)
  分离宿主能力与目标等级;`_cachyos_preflight_emulation` 在 arch-install 主入口
  dry-run 门后接线。lib/chroot.sh 的 CHROOT_EMULATE 路径保留但仅限 TCG 支持
  的指令集(v2 宿主建 v3 镜像可用):显式 qemu-x86_64-static 前缀执行(不经
  binfmt;qemu 不做 PATH 查找,命令必须绝对路径),QEMU_CPU=max 让 CPUID 如实
  报告,unshare -m 私有挂载 proc/sys/dev。devices/8845hs.sh 钉回 v3(Zen4/5
  构建机上可改回 znver4)。tests/run.sh +2(共 245):拒绝消息与 AVX-512 原因
  回归防护。
- 2026-08-22:cachyos 仓库等级检测修复:`ld.so --help` 对不支持的级别也输出
  裸级别名行(v3-only 机上 x86-64-v4 无 "(supported, searched)" 后缀),旧判定
  只 grep 字符串存在 → v3-only 构建宿主(2700X)误判 v4,chroot -Syu 拉入 v4
  二进制后 pacman 一执行即 Illegal instruction。`_cachyos_detect_level` 改为
  必须匹配 "(supported";tests/run.sh +2(共 235)。devices/8845hs.sh 同步钉
  CACHYOS_REPO=v3(chroot 内二进制在构建宿主 CPU 执行,等级上限由构建机决定)
- 2026-08-22:新增 `modules/zfs.sh`(可选,`--extra-modules zfs` 启用,不进
  profiles)。范围:数据池能力(内核模块+用户态+enable zfs-import-cache/
  zfs-mount;两服务带 Condition 守卫,空系统静默跳过无 failed unit),根文件
  系统仍是 btrfs,不支持 root on zfs,mkinitcpio 不动。包来源按 distro 分支:
  cachyos 装 `${KERNEL_PKG}-zfs`([cachyos*] 自带按内核变体预编译、依赖锁内核
  精确版本的模块包,不拉 zfs-utils 需显式同装);arch 配 [archzfs]
  (archzfs.com 已停更,现由 GitHub Releases 分发,签名 key 轮换为
  3A9917BF0DED5C13F69AC68FABEC0A1208037BE9,--recv-keys/--lsign-key 同 cachyos
  keyring 手法)+ archzfs/zfs-linux。版本错位防护:[archlinuxcn] 的 zfs-utils
  (2.4.4)比 cachyos/archzfs(2.4.3)新,pacman 按版本取最高会抢装造成用户态/
  内核模块 minor 错位(import 报 version skew),故统一 `<repo>/<pkg>` 限定名
  钉死同源。archzfs 段插 [core] 前沿用 head/tail 拼接(sed r/e 会吞 [core]
  的 Include 行,cachyos.sh 同款教训)。devices/8845hs.sh 重写:钉
  DISTRO=cachyos + CACHYOS_KERNEL=server + EXTRA_MODULES=zfs +
  MY_SWAP_SIZE=128G(2×内存,zswap 溢出兜底)+ ttm.pages_limit/page_pool_size
  =16777216(GTT=64G 全内存)+ SIZE=160G(rootfs+128G swapfile)。
  tests/run.sh +9 项 zfs 断言共 233 项全过;zfs.sh shellcheck 无告警。
- 2026-08-22:移除 `distro/cachyos.sh` 的 `systemd-boot-manager`(AUR)。原因:
  该 path unit 假定合并布局 `${ESP}/vmlinuz-*` + `${ESP}/loader/entries/`,本项目
  `lib/disk.sh` 是 `/efi`(纯 ESP)+ `/boot`(XBOOTLDR)双区,内核与 entries
  都在 `/boot`,不在 `/efi`,systemd-boot-manager 会找错位置。装包/配置/
  enable 链路的硬约定:`enable` 在哪台机器都会触发失败,故整体移除比
  conditional 包装更稳。新内核装好后用户需手 `bootctl install` 或复用
  既有的 `install_bootloader` 路径(`lib/disk.sh:108` 已 `--esp-path=/efi
  --boot-path=/boot`)。tests/run.sh 同步:原"装 systemd-boot-manager"
  断言改反向断言"不装"。
- 2026-07-28:设计文档与执行计划定稿;niri/uwsm 建议文档存于旧仓库
  `arch-image-creation/niri-uwsm-notes.md`
- 2026-07-28:全部实现完成。骨架(lib×4 + 主入口)、distro×2、模块×24、
  profiles×2、config 模板、tests/run.sh(132 项,全过)、shellcheck 无 error、
  README × 2。修复:dry-run 免 root、EXTRA/SKIP 逗号字符串归一化、
  local 同行展开顺序(set -u)、done 保留字改名 seen、PROFILES_DIR 未定义
- 2026-07-28:第二轮 4 项改进。mirrorlist 文件名全面对齐官方包
  (original 模式装 pacman-mirrorlist / archcn-mirrorlist-git,--overwrite
  覆盖引导单行文件);ananicy-cpp 仅 CachyOS 装+enable(Arch 上有问题,
  CachyOS 的 cachyos-settings 自带调优);ssh 模块强制 MY_SSH_PUBKEYS 并写
  authorized_keys(密码登录已禁用,无 key 即锁死);确认 systemd-repart
  静态启用无需额外配置(growfs.sh 注释)。tests 148 项全过
- 2026-07-28:内存三选项。mem-zswap(默认,tmpfiles.d 写 zswap 参数——
  已验证 sysctl/modules-load/modprobe.d 对内建 zswap 均不可行,tmpfiles.d
  是 Arch Wiki 推荐写法;zswap 需后备 swap 设备,模块内建 btrfs NOCOW
  swapfile,独立嵌套 subvol /swap,MY_SWAP_SIZE 默认 4G、"0"=不建);
  mem-zram(zram-generator + /etc/systemd/zram-generator.conf,generator
  自动实例化服务);两者 mod_conflicts 互斥;不要 swap 即从 profile 删行。
  镜像默认 --size 20G→32G(容纳 swapfile)。tests 全过
- 2026-07-28:MY_SWAP_SIZE=0 退回 zram(mem-zswap 内回退逻辑);
  镜像改稀疏分配(qemu-img preallocation=off,du 只占真实数据)+
  cleanup 时 fstrim punch 空洞(配合 pacman -Scc 回收宿主机空间)
- 2026-07-29:CachyOS 路径首次端到端实证(14 次镜像 build,全部修复已验证):
  1) cachyos.sh 补 distro_base_packages()——主入口只 source 选中的 distro 文件,
     缺省时 pacstrap 静默退化为裸 base(缺 linux-firmware/efifs/iptables-nft)
  2) pacman_install 固定注入 -S,与 -U/-Syu 冲突(报 only one operation):
     四处 -U 改 chroot_run pacman -U;distro_setup_repos 的 -Syu 直写 pacman -Syu
  3) keyring -U 的 PGP import 询问读 /dev/tty,管道/--noconfirm 均无效:
     先 pacman-key --recv-keys + --lsign-key F3B607488DB35A47(轮换时更新 ID)
  4) arch-chroot 把 chroot /tmp 挂成 tmpfs:sed/仓库段插入改宿主侧直接操作
     $MNT_DIR/etc/pacman.conf;head/tail 拼接插到 [core] 之前(sed r/e 插到行后
     会让 [core] 丢自己的 Include 行,实测)
  5) Architecture = auto 不认 v3/v4 标签:v3→x86_64 x86_64_v3,
     v4/znver4→x86_64 x86_64_v3 x86_64_v4([cachyos] 基础库混有 v3 标签包)
  6) pacman 对同一 host 有错误预算(too many errors from <host>, skipping):
     MY_CACHYOS_MIRRORLIST 含优化路径时自动拆分 opt/base 两个 mirrorlist 文件
  7) distro_base_packages 加 btrfs-progs:内核安装触发 mkinitcpio 的 fsck hook
     找不到 btrfsck 会以 "errors were encountered during the build" 非零退出
  8) pacman_install 的 -Sc 前 rm -rf 缓存目录 download-* 残留(文件或目录,
     否则 -Sc 报 Error reading fd 7)
  9) KERNEL_PKG 契约改全局变量:函数设 KERNEL_PKG+KERNEL_PKGS 不再 echo——
     $(distro_kernel_packages) 的子 shell 会丢掉赋值(install_bootloader 需要)
  10) dev-tools 移除 wakatime(官方仓库没有,仅 AUR wakatime-cli)
  已知问题(已解决,见下条):官方 extra 已下架 nvidia 闭源包;当时误判
  USTC/NJU 未同步 znver4(实际是 znver4 仓库在 x86_64_v4/ 路径下,已纠正)
- 2026-07-29:gpu-nvidia 模块修复:闭源 nvidia 包已下架 → 按 distro 选预编译
  包(arch 用 nvidia-open 绑官方 linux;cachyos 用仓库自带
  $KERNEL_PKG-nvidia-open,按内核变体预编译,不用 DKMS)。znver4 纠正:
  此前"全球删除/国内未同步"结论错误——znver4 仓库位于 x86_64_v4/ 路径
  (wiki:znver4 与 v4 共用 mirrorlist;包 arch 标签同为 x86_64_v4),
  USTC/NJU 均同步。cachyos.sh 修正:znver4 的 archdir=znver4 → x86_64_v4、
  mirrorlist 包 cachyos-v3 → cachyos-v4;cachyos-mirrorlist.china 注释更正,
  v4/znver4 共用该文件。tests 171 项全过
  新增 config/cachyos-mirrorlist.china(NJU/USTC 四行)+ MY_CACHYOS_CDN/
  MY_CACHYOS_MIRRORLIST 配置项;tests 171 项全过;shellcheck 无 error
- 2026-07-29:CachyOS 官方安装器(new-cli-installer)规则吸收:
  1) desktop-kde/desktop-niri 按 DISTRO==cachyos 加 cachyos-kde-settings+
     cachyos-nord-kde-theme-git / cachyos-niri-settings(用户指定)
  2) distro_post_install 加 cachyos-hooks + cachyos-zsh-config(官方:
     用户 shell=zsh 自动装;cachyos-hooks 实测只是 alpm hooks,
     不含 mkinitcpio preset,不解决 fallback)
  3) base.sh 用户组对齐官方:加 rfkill,sys,lp,video,network,storage,audio
  4) mem-zswap 在 swapfile 路径写空 /etc/systemd/zram-generator.conf
     禁掉 cachyos-settings 自带的 zram0(zram-size=ram 会吃全部内存,
     与 swapfile+zswap 冲突;/etc 同名文件优先 /usr/lib)
  5) arch-install 末尾清空 machine-id(dd/克隆多机防撞,首启自动生成)
  6) install_bootloader 的 fallback 条目改为按 initramfs 文件存在性写
     (CachyOS preset 只建 default,原条目指向不存在的 img)
  官方调研备忘:chwd(硬件驱动自动检测)与 gpu-* 显式模块思路相反不吸收;
  官方 btrfs @/@home/... 多 subvol 布局、systemd hook mkinitcpio、
  zswap.enabled=0 内核参数均与本仓设计不同,不动。tests 171 项全过
- 2026-07-29:对照原脚本全文补齐遗漏。清理:random-seed 两处
  (/var/lib/systemd/ 与 /efi/loader/,克隆防撞)+ 镜像缓存 rm -rf 整个
  /var/cache/pacman/pkg(原脚本同款,顺带清 pacstrap/download-* 残留);
  配置:pacman.conf 补 UseSyslog;服务:cli-tools 补 enable atd.service。
  其余逐项核对无缺失(mkinitcpio -P、efifs 驱动、loader entries、
  enable 清单、bootstrap.sh 私活归 hooks)。tests 172 项全过
- 2026-07-29:MY_KERNEL_PARAMS 配置项(lib/disk.sh boot entry options 行尾
  追加,空则不追加)。用途实例:AMD iGPU 跑 LLM 扩 GTT——amdgpu.gttsize 自
  内核 6.13 已废弃(AMD 官方指明改用 ttm.pages_limit;前缀用 ttm. 不用
  amdttm.;页数=GB×262144;built-in 模块只能走 cmdline,modprobe.d 无效)。
  hx370 设 100% 内存=16777216 页(AI Max 395 实测 100% 可用;pages_limit 是
  上限非预留,挤压时走回收/swap)。.gitignore 加 config/config.*.sh
  (各目标机专用配置不提交;config.hx370.sh 曾被误提交已 amend 移除)。
  tests 176 项全过
- 2026-07-29:新增 modules/gpgpu.sh(可选,不进 profiles;参考 Arch Wiki
  GPGPU 页)。MY_GPGPU=amd|nvidia|intel,空=skip,无效=die;--extra-modules
  gpgpu 启用。公共包 ocl-icd+clinfo+opencl-headers;amd=rocm-opencl-runtime+
  rocm-hip-runtime+hip-runtime-amd(LLM 用 HIP;Polaris 及更老需
  ROC_ENABLE_PRE_VEGA=1 自加 environment.d);nvidia=opencl-nvidia+cuda 完整
  toolkit(数 GB);intel=intel-compute-runtime(NEO,Gen12+/独显;Gen8/9/11
  老核显自行用 AUR legacy,不管)。不装虚拟包 opencl-driver(字母序坑,
  同 gpu-intel);与 gpu-* 驱动模块独立不 mod_requires(headless/容器场景
  驱动可来自别处);CachyOS 同步 extra 包名一致无 distro 分支。
  tests 185 项全过,shellcheck 无 error
- 2026-07-29:镜像端到端 qemu 实证(qemu-full+edk2-ovmf;OVMF.4m.fd 在
  /usr/share/edk2/x64/ 不是 ovmf/;-enable-kvm + NVMe 仿真——initramfs
  autodetect 只含宿主硬件模块,IDE/virtio_blk 会找不到根;-vga none 让
  OVMF/sd-boot 控制台回落串口;user-mode net hostfwd 2222→32200)。
  抓到并修复两个必现 bug:
  1) modules/ssh.sh 补 chroot_enable sshdgenkeys.service——sshd.service 只有
     After=sshdgenkeys(仅排序不拉入),不 enable 首启无 host key 必失败;
     刻意不在安装时烘 key(dd/克隆多机 host key 会全相同)
  2) growfs 的 repart Type=linux-root 非法(Failed to parse partition type),
     改 DPS 别名 root——此前"repart 静态启用"只是静态检查,growfs 从未
     真正工作过
  复验(build19 + qemu -snapshot 保镜像 pristine):failed units 空、repart
  Partition table written、根扩到 75G、host key 首启 4 枚、zswap
  Y/zstd/20、swapfile 64G 无 zram、cmdline ttm 参数生效、atd enabled、
  machine-id 首启生成。教训:qemu 读镜像前必须确认构建进程已退出
  (中途 boot 必失败回 OVMF 菜单);pkill -f 的模式会匹配自身命令行
  (用 [x] 括号 trick 防自杀)。tests 186 项全过
- 2026-07-31:默认启用 auditd.service。`modules/auditd.sh` 装 `audit` 包 +
  `chroot_enable auditd.service`,装包与 enable 在同一模块内(符合"装包/enable
  必须同模块"硬约定),不写规则、不装 audispd-plugins、不配转发;`profiles/
  server.conf` 与 `profiles/desktop.conf` 各加入 `auditd` 模块。决策依据:
  `audit-in-dmesg.md` 2026-07-31 本机实测,auditd 取得 kernel audit listener
  (PID 1310716)后,新增 audit 事件不再持续走 kernel printk,`audit.log` 落盘
  正常;在无 rules 状态下 auditd 仍接收 PAM/daemon startup 等事件。该改动改写
  了所有 profile 装出来的机器的安全姿态:会写 `/var/log/audit/audit.log`、
  监听 syscall,需要个性化规则/容量/轮转/failure 策略时请另写配置或
  `--skip-modules auditd` 关闭。`audit-in-dmesg.md` 留作风险审阅文档,未跟踪、
  不进本次 commit。
- 2026-07-29:hx370 真机 dd 后实测修复三则:
  1) repart 只扩分区不扩 btrfs 文件系统(首启日志有 Partition table written
     但无 fs grow 行;第二启分区 930G/fs 75G 时报 No changes,证实它不把
     "分区>fs"视为待办)→ growfs 模块加 systemd-growfs-root.service
     (btrfs filesystem resize max /,改走 fstab x-systemd.growfs 选项(generator 实例模板自带 After=systemd-repart.service))
  2) 多网口只插一根线时未接线口永远 no-carrier,wait-online 默认等全部
     managed 口 2 分钟超时失败 → network-networkd 加 drop-in 改 --any
  3) ESP 默认 fmask=0022,bootctl 报 random-seed world accessible 安全警告
     → mount_target 挂 /efi 加 fmask=0077,dmask=0077(genfstab 会记录进
     fstab;systemd 官方建议 ESP root-only)
  真机(192.168.15.216)已同步部署验证:根 931G、failed 空、ttm 16777216
  生效、11 项关键服务 active。tests 189 项全过
- 2026-08-03:新增 `--device NAME` 设备预设。动机:多台固定硬件设备(hx370
  等)各有固定参数(cputype/distro/内核变体/gpu 模块/MY_KERNEL_PARAMS 的
  ttm GTT 值),此前只能"半个 config 文件 + 记一堆 CLI 参数"。实现:
  prescan_args 先提取 --device/--config(--modules/-h 的提前 exit 一并移入,
  否则 parse_args 后移会让无 config.sh 时 --modules 回归误报缺配置);
  load_device 在 config.sh 之后、parse_args 之前 source devices/NAME.sh
  (NAME 限 [a-z0-9-] 防路径穿越,缺失时 die 并列出可用设备)。叠加顺序:
  内置默认 → config.sh → devices/X.sh → CLI 显式参数。TARGET/FORCE/DRY_RUN
  不可固化;PROFILE 约定每次显式传;--extra/--skip-modules 对设备默认是
  覆盖非追加。devices/*.sh gitignored,模板 devices/example.sh tracked。
  tests 202 项全过(新增 13 项),shellcheck 无 error
- 2026-08-08:multilib 由 distro_setup_repos 启用(arch.sh + cachyos.sh)。
  原在 modules/pacman.sh 启用,意味着 --skip-modules pacman 时 multilib
  仍处于注释状态(默认 pacman.conf 出厂即注释),wine/steam 等 32 位依赖
  装不了,gaming 的 mod_requires pacman 只是兜底关联,其他用到 32 位包
  的场景(用户自加模块)也漏。下放到 distro_setup_repos:arch.sh 由原
  no-op 改为 uncomment `[multilib]`+`Include`;cachyos.sh 在
  `_cachyos_detect_level` 之前同款 sed([multilib] 在 [core] 之后,
  后置插入的 cachyos-* 段不影响)。modules/pacman.sh 删原 sed,留一行
  注释指向 distro。tests 210 项全过(新增 3 项:两 distro 各 +1、
  pacman 模块不再含 uncomment 模式的反向断言),shellcheck 无 error
- 2026-08-17:构建 hx370+kde 镜像(96G dd-able)期间实测修复四类问题:
  1) NJU 在本网络对 .db/.sig 间歇 TLS connect error / 500,触发 pacman
     too-many-errors 放弃整笔事务——影响 pacstrap 与 chroot -Sy。修复:
     `config/hx370-mirrorlist.txt`(gitignored,host mirrorlist 旁路用,
     USTC/aliyun/tuna 等实测可达源)+ `config/hx370.sh` 的 MY_MIRRORLIST_FILE
     指过去;旁路覆盖宿主 /etc/pacman.d/mirrorlist(pacstrap 读宿主 mirrorlist,
     `--mirrorlist config` 仅影响 chroot 内 pacman);`config/cachyos-mirrorlist.china`
     同步剔除 NJU,USTC 升首位 + huaweicloud 二位(aliyun/tuna 不同步 cachyos)
  2) `modules/base.sh` useradd -G docker:docker 模块安装前 docker 组不存在,
     useradd 返回 exit 6(set -e 杀脚本)。修复:docker 在 RESOLVED_MODULES 时
     先 `chroot_run groupadd -f docker`(-f 静默通过,后续 docker 包 install 仍
     装同组,id 恒等)。默认 --mirrorlist copy 走不同事务路径,该错误一直藏着;
     --mirrorlist config 暴露
  3) `modules/pacman.sh` `--mirrorlist config` 下接管 mirrorlist 时报
     "target not found: archcn-mirrorlist-git"——实际包名 archlinuxcn-mirrorlist-git
     (本仓文件路径 `/etc/pacman.d/archcn-mirrorlist` 是对的,只包名错)。
     修复 modules/pacman.sh 行 63 与 tests/run.sh 行 120
  4) hx370 镜像默认 64G swapfile(modules/mem-zswap 内建 btrfs NOCOW,sibling
     subvol /swap);镜像大小 96G 给 rootfs 与装载缓冲;MY_NTP_SERVERS 留空即
     不写入额外 NTP server(chrony 默认 pool)
  经验:1) `--mirrorlist config` 只覆盖 chroot 内 pacman,pacstrap 用宿主 mirrorlist,
     旁路需手动覆盖或预改造宿主文件;2) wrapper 脚本 EXIT trap 在 `exec` 后
     不保留,必须手动 restore 宿主改动;3) archlinuxcn 包名漂移需追仓库公告
  实测镜像:7.6G 占用(96G sparse),1128 包,linux-cachyos-bore 7.1.8,
  cachyos-hooks + cachyos-settings + cachyos-zsh-config 链路完整,fstab 含
  /swap/swapfile 64G + /efi fmask=0077 + repart systemd-growfs-root.service 已 enable
- 2026-08-17:hx370 真机第二轮:dd 后分区扩了、文件系统没扩(930G 分区里
  btrfs 卡在镜像原大小 94.7G,Device slack 835G)。诊断+修复:
  1) 分区侧 OK:systemd-repart + /etc/repart.d/50-root.conf(Type=root)首启
     日志 "94.7G → 930.2G / Partition table written",与 2026-07-29 结论一致
  2) fs 侧两处全断:a) lib/disk.sh 挂载根时带 x-systemd.growfs 指望 genfstab
     记进 fstab——错。内核丢弃 x-*(util-linux 只写 utab),genfstab 只读
     /proc/self/mountinfo(本机 loop+btrfs 实测复现),fstab 根行从未有过该选项,
     systemd-growfs-root.service(fstab-generator 靠它接线)从未被拉起;
     b) repart 配置里的 GrowFileSystem 是不存在的 key(261 man/binary 均无,
     静默忽略),属无效字段
  修复:modules/growfs.sh 装完后直接补写 fstab 根行(awk 追加 x-systemd.growfs
  到 options;注意 genfstab 用空格对齐列宽,$2 是 "/          ",匹配必须 trim;
  补丁带行数+匹配双防护,防 awk 转义错误产出坏 fstab——真机远程修机时踩过);
  repart.d 删无效行;lib/disk.sh 删无效挂载选项+纠正注释。真机端到端验证:
  fstab 补上该选项后 daemon-reload 即见 /run/systemd/generator/-.mount.wants/
  systemd-growfs-root.service + local-fs.target.d/50-order drop-in;手工
  systemctl start 后根 931G(70G used / 860G avail)
  另:该机 KDE autologin 闲置 15 分钟被 powerdevil 自动休眠过一次(SSH 断连),
  与本修复无关;无人值守机器建议 KDE 能源设置关自动休眠或 mask suspend.target
  tests 212 项全过(新增 2 项:growfs 补写 fstab、回归防护 GrowFileSystem)
- 2026-08-21:四个小增项。
  1) modules/gui-apps.sh 加 cachyos-firefox-settings(DISTRO==cachyos 守卫,
     仅 [cachyos] 仓库有该包);
  2) modules/dev-tools.sh 加 opencode;
  3) modules/desktop-kde.sh 在原有 cachyos 守卫块里加 cachyos-themes-sddm;
  4) distro/cachyos.sh 的 distro_post_install 增 systemd-boot-manager
     (新内核装好后自动更新 systemd-boot 条目的路径单元,免手 bootctl)。
     tests/run.sh 加 5 项断言,gui-apps.cachyos-firefox-settings + 守卫、
     dev-tools.opencode、desktop-kde.cachyos-themes-sddm、
     cachyos.systemd-boot-manager。
- 2026-08-21:modules/dev-tools.sh 加 shellcheck([extra] 官方包,非 AUR),
  tests/run.sh 加 1 项断言。
- 2026-08-21:neochat/tokodon 从 desktop-kde 移到 gui-apps。这两个是 KDE
  原生(Kirigami/QML),会拉入 KF6 deps,此前归 desktop-kde;现在作为社交
  客户端归 gui-apps,niri 用户也能用(KF6 deps 自动拉入)。改动:desktop-kde
  的"KDE 专属应用"段删两包,gui-apps 末尾追加;tests/run.sh 同步更新
  原 `gui-apps 不应含 KDE 专属应用` 断言(改成只禁 dolphin/kate 等系统应用,
  不再禁 tokodon),新增 4 项断言(neochat/tokodon 各在/不在的位)
- 2026-08-17:cleanup 追加删除 /var/lib/dbus/machine-id(rm -f,可能是
  /etc/machine-id 的 symlink 或独立副本,不一定存在;dbus 首启时从
  /etc/machine-id 重建)。与既有 machine-id 清空/dd 防撞逻辑同组
