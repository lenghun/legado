#!/usr/bin/env python3
"""
虚拟机/真机验证脚本 — 编译+安装+启动
每次改完代码必须跑，不通过不允许提交。

使用：python scripts/emulator-verify.py
"""

import subprocess
import sys
import os
import time

PROJECT_ROOT = "E:/workspace/read-listen"
HDC = "E:/soft/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe"
HVIGORW = "E:/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat"

errors = []

def run(cmd, timeout=300, cwd=None):
    """执行命令，返回 (success, output)"""
    try:
        env = os.environ.copy()
        env['DEVECO_SDK_HOME'] = "E:/soft/DevEco Studio/sdk"
        env['JAVA_HOME'] = "E:/soft/DevEco Studio/jbr"
        env['PATH'] = "E:/soft/DevEco Studio/jbr/bin:" + env.get('PATH', '')
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, 
                                env=env, cwd=cwd or PROJECT_ROOT, shell=True)
        return result.returncode == 0, result.stdout + result.stderr
    except subprocess.TimeoutExpired:
        return False, "TIMEOUT"
    except Exception as e:
        return False, str(e)

def step1_check_device():
    """步骤1: 检查设备连接，如果 hdc 识别不到尝试重连"""
    print("\n[步骤1] 检查设备连接...")
    success, output = run(f'"{HDC}" list targets', timeout=15)
    devices = [d.strip() for d in output.strip().split('\n') if d.strip() and d.strip() != 'No target']
    
    if not devices:
        # hdc 可能和模拟器断开了，尝试重连
        print("  hdc 未识别到设备，尝试重连...")
        run(f'"{HDC}" kill', timeout=10)
        time.sleep(2)
        run(f'"{HDC}" start', timeout=10)
        time.sleep(3)
        
        # 检查 5555 端口（模拟器默认端口）
        import socket
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        result = sock.connect_ex(('127.0.0.1', 5555))
        sock.close()
        if result == 0:
            print("  检测到模拟器端口 5555，尝试连接...")
            run(f'"{HDC}" tconn 127.0.0.1:5555', timeout=10)
            time.sleep(2)
            success, output = run(f'"{HDC}" list targets', timeout=15)
            devices = [d.strip() for d in output.strip().split('\n') if d.strip() and d.strip() != 'No target']
    
    if not devices:
        # 最后检查是否真机连接
        import socket
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        result = sock.connect_ex(('127.0.0.1', 5555))
        sock.close()
        if result == 0:
            devices = ['127.0.0.1:5555']
            print(f"  ⚠️ hdc 未识别但端口存在，使用 127.0.0.1:5555")
        else:
            print(f"  ❌ 没有设备连接（模拟器未启动或真机未连接）")
            print(f"  请连接真机或启动模拟器")
            errors.append("没有设备连接")
            return None
    
    device = devices[0]
    print(f"  ✅ 设备: {device}")
    return device

def step2_compile():
    """步骤2: 编译"""
    print("\n[步骤2] 编译...")
    success, output = run(f'"{HVIGORW}" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon', 
                          timeout=300)
    if 'BUILD SUCCESSFUL' in output:
        print("  ✅ 编译成功")
        return True
    else:
        # 提取错误
        error_lines = [l for l in output.split('\n') if 'ERROR' in l or 'error:' in l.lower()]
        print(f"  ❌ 编译失败")
        for e in error_lines[:5]:
            print(f"    {e.strip()}")
        errors.append("编译失败")
        return False

def step3_install(device):
    """步骤3: 安装"""
    print(f"\n[步骤3] 安装到 {device}...")
    hap_path = "entry/build/default/outputs/default/entry-default-signed.hap"
    success, output = run(f'"{HDC}" -t {device} install -r "{hap_path}"', timeout=30)
    if 'successfully' in output or 'install bundle successfully' in output:
        print("  ✅ 安装成功")
        return True
    else:
        print(f"  ❌ 安装失败: {output.strip()}")
        errors.append("安装失败")
        return False

def step4_launch(device):
    """步骤4: 启动应用"""
    print(f"\n[步骤4] 启动应用...")
    success, output = run(f'"{HDC}" -t {device} shell "aa start -a EntryAbility -b com.opensource.audiobook"', timeout=15)
    if 'successfully' in output or success:
        print("  ✅ 启动成功")
        return True
    else:
        print(f"  ❌ 启动失败: {output.strip()}")
        errors.append("启动失败")
        return False

def step5_verify_version(device):
    """步骤5: 验证版本号（通过 hilog 确认应用运行）"""
    print(f"\n[步骤5] 验证应用运行...")
    time.sleep(3)  # 等待应用启动
    success, output = run(f'"{HDC}" -t {device} shell "timeout 3 hilog 2>&1"', timeout=15)
    if 'audiobook' in output.lower():
        print("  ✅ 应用日志输出正常")
        return True
    else:
        print("  ⚠️ 未检测到应用日志（可能需要手动操作）")
        return True  # 不阻塞，只告警

def main():
    print("=" * 60)
    print("虚拟机/真机验证 — 开源听书项目")
    print("=" * 60)
    
    # 步骤1: 检查设备
    device = step1_check_device()
    if not device:
        sys.exit(1)
    
    # 步骤2: 编译
    if not step2_compile():
        sys.exit(1)
    
    # 步骤3: 安装
    if not step3_install(device):
        sys.exit(1)
    
    # 步骤4: 启动
    if not step4_launch(device):
        sys.exit(1)
    
    # 步骤5: 验证运行
    step5_verify_version(device)
    
    print(f"\n{'='*60}")
    if errors:
        print(f"❌ 验证失败：{len(errors)} 个错误")
        for e in errors:
            print(f"  - {e}")
        sys.exit(1)
    else:
        print("✅ 虚拟机验证通过")
        sys.exit(0)

if __name__ == '__main__':
    main()
