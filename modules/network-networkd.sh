#!/usr/bin/env bash
# modules/network-networkd.sh — systemd-networkd(server/VPS 用;桌面用 network-nm)
# enable 服务:systemd-networkd.service。
# systemd-resolved:disable service 让其不持久运行;反向 enable 它 [Install]
# Also= 联动的 varlink/monitor socket,这样 networkd 通过 D-Bus 推 DNS 时
# socket 按需拉起 resolved,resolved 写 stub-resolv.conf 后退出,见 mod_install。

# 匹配规则设计(不预知 eth0/enp3s0 接口名,只匹配物理以太网卡,排除虚拟接口):
# - 仅写 Type=ether 会误伤 Calico 的 cali* 及 Docker/K8s 所有 veth 网卡:
#   veth 无 udev DEVTYPE,Type=ether 走 ARPHRD_ETHER 回落同样得 "ether"
#   (networkd-link.c 实测 cali 的 networkctl TYPE 列就是 ether)。后果:
#   1) networkd 在 cali 上拉起 DHCP、把链路置 UP 并卡在 configuring/degraded,
#      干扰 Calico 对点对点 veth 与路由的管理;
#   2) 00-ether.link 也会套到 cali 上,udev 刷 ring buffer/WoL/flow control
#      刷出大量 "Operation not supported"(K8s/Calico 节点实机日志实测)。
# - Kind= 匹配 netlink IFLA_INFO_KIND:物理网卡无 link kind(NULL),
#   而 veth/netkit/macvlan/macvtap/tap/dummy/bridge/bond/vlan 都有各自 kind。
#   全负向列表对 kind=NULL 的物理网卡恒为真,对上述虚拟 kind 恒为假。
# - 语法硬坑(读 systemd v263 src/shared/net-condition.c 源码 + 真 networkd 实测):
#   config_parse_match_strv 只在【行首】解析一次 '!',再把它补到后续每个词前!
#   因此正确写法是 `Kind=!veth netkit ...`(! 只在行首一次),切勿写成
#   `Kind=!veth !netkit`(后者会把第二个词拼成 "!!netkit" 永不命中)。
#   WiFi(Type=wlan)不在本模块范围(桌面由 network-nm 管);多物理口全 DHCP,
#   配合下方 wait-online --any 避免未插线口拖慢启动。
mod_install() {
    chroot_write_file /etc/systemd/network/00-ether.link <<'EOF'
[Match]
Type=ether
Kind=!veth netkit macvlan macvtap tap dummy bridge bond vlan

[Link]
RxChannels=max
TxChannels=max
OtherChannels=max
CombinedChannels=max
AutoNegotiationFlowControl=yes
RxBufferSize=max
TxBufferSize=max
WakeOnLan=on
EOF
    chroot_write_file /etc/systemd/network/00-dhcp.network <<'EOF'
[Match]
Type=ether
Kind=!veth netkit macvlan macvtap tap dummy bridge bond vlan

[Network]
DHCP=yes
EOF
    # 多网口机器只插一根线时,未接线的口永远 no-carrier/configuring,
    # wait-online 默认等全部 managed 口会 2 分钟超时失败(hx370 eth0/eth1 实测);
    # --any 改为任一口 routable 即成功
    chroot_write_file /etc/systemd/system/systemd-networkd-wait-online.service.d/any.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/lib/systemd/systemd-networkd-wait-online --any
EOF
    chroot_enable systemd-networkd.service
    # systemd-resolved:disable service 让其不持久运行,但 [Install] 段含
    # Also=systemd-resolved-varlink.socket systemd-resolved-monitor.socket
    # (systemd >= 254 实测),`systemctl disable` 会通过 Also= 联动 socket
    # 一起禁掉——此时 networkd 经 D-Bus 推 DNS 无人接收,/run/systemd/resolve/
    # 永远不存在,/etc/resolv.conf 留空模板,系统无 DNS(opi5plus ARM 实测)。
    # 反向 enable 这两个 socket:D-Bus 第一次调用时 socket 按需拉起 resolved,
    # resolved 写 /run/systemd/resolve/stub-resolv.conf 后退出,无持久进程。
    # 顺序敏感:disable 必须在 enable 之前(否则 enable 会被 disable 再次联动禁掉)。
    chroot_run systemctl disable systemd-resolved.service
    chroot_run systemctl enable systemd-resolved-varlink.socket systemd-resolved-monitor.socket
    # /etc/resolv.conf 是 filesystem 包自带的占位文件(只有注释、零 nameserver),
    # symlink 到 stub-resolv.conf 后,resolved 启动时会自动写入 nameserver。
    # ln -sf 在源不存在时也能建 symlink(/run/systemd/resolve/ 首启才出现)。
    # 必须宿主侧操作:arch-chroot 会把宿主 /etc/resolv.conf bind 进 chroot,
    # chroot 内替换它报 EBUSY(limine 构建实测);bind 只在 chroot 挂载命名空间
    # 内,宿主侧 $MNT_DIR 下是底层占位文件可自由替换。
    ln -sf /run/systemd/resolve/stub-resolv.conf "$MNT_DIR/etc/resolv.conf"
}

mod_conflicts() { echo network-nm; }
