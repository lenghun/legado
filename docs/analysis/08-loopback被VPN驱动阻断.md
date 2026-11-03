# Windows工作站已知问题：loopback被VPN驱动阻断

## 元凶

`VPNService`（Array Networks SSL VPN）的网络过滤驱动。即使VPN没有活跃连接，只要VPNService服务在运行，驱动就拦截本机TCP loopback流量（127.0.0.1全部100%丢包）。

## 影响范围

所有依赖本机loopback通信的工具：
- hermes CLI（asyncio事件循环创建挂死）
- hdc（HarmonyOS设备连接器，client连不上server）
- 任何client→server走127.0.0.1的程序

## 快速判断

```powershell
ping -n 2 127.0.0.1    # 100%丢包 = 被阻断
```

## 案例1: hermes CLI卡死（2026-08-13）

Python的`socket.socketpair()` Windows fallback硬编码用127.0.0.1，loopback被阻断时asyncio事件循环创建挂死。

修复：`hermes_bootstrap.py`中`_patch_socketpair_ipv6_fallback()` monkey-patch，IPv4失败fallback到IPv6 `::1`。

## 案例2: hdc list targets返回空（2026-08-27）

hdc server进程在跑、端口8710在Listen，但所有hdc命令返回空。hdc日志显示USB watcher死锁，但实际第一原因是client→server通信断了（loopback被阻断）。

修复：
```powershell
# 停VPNService（需提权）
Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile","-Command","Stop-Service VPNService -Force" -Verb RunAs -Wait
Start-Sleep -Seconds 2

# 验证loopback恢复
ping -n 2 127.0.0.1    # 应0%丢包

# 重启hdc
& $hdc kill; Start-Sleep 2; Start-Process $hdc -ArgumentList "start" -WindowStyle Hidden

# 无线调试连接
& $hdc tconn 192.168.3.26:34773
& $hdc list targets    # 应返回设备列表

# 覆盖安装hap（-r保留数据）
& $hdc -t 192.168.3.26:34773 install -r entry-default-signed.hap
& $hdc -t 192.168.3.26:34773 shell "aa start -a EntryAbility -b com.opensource.audiobook"
```

## 注意

- hdc kill禁止（用`Stop-Service VPNService`代替）
- VPNService停了之后loopback恢复，hdc正常工作
- 无线调试可绕过USB watcher死锁问题

## 附录：API Key归档

### DeepSeek
- 厂商：DeepSeek
- API Key：sk-****（2026-11-03 已脱敏；原值见 git 历史 commit ea3d5ff；该 key 应轮换作废，勿恢复明文）
- API地址：https://api.deepseek.com/v1
- 可用模型：deepseek-v4-flash, deepseek-v4-pro, deepseek-v4-flash-vision-exp
- 注意：deepseek-v4-flash-vision-exp 支持视觉多模态

### 火山引擎（volcengine）
- 厂商：火山引擎AI Gateway
- API Key：177db942-****（2026-11-03 已脱敏；原值见 git 历史 commit ea3d5ff；该 key 应轮换作废，勿恢复明文）
- API地址：https://st8tp3ajl0df3n8b8l8qu.apigateway-cn-beijing.volceapi.com/v1
- 可用模型：glm-5.1, glm-5.2, glm-5.3, deepseek-v4-flash, deepseek-v4-pro等
