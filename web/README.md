# 本机 VIO 网页控制台

不改变 FPGA 接口或调度算法。浏览器 → 本机 Python HTTP 服务 → 当前 Vivado 中的 Tcl 桥接 → VIO。仅监听 `127.0.0.1`，不依赖第三方 Python 包、不发布到互联网。

## 启动

1. 用当前 `artifacts/elevator_top.bit` 和配套 `.ltx` 下载板卡，在 Vivado Hardware Manager 中打开设备。此版本应包含待停弱光显示及 3 秒长按阈值。
2. 将示例路径替换为本地工程目录，在这个 Vivado 的 Tcl Console 执行。

   ```tcl
   cd {/path/to/ax7020-dual-elevator}
   source scripts/vio_web_bridge.tcl
   ```

3. 在本机终端进入工程目录并运行。

   ```bash
   python3 web/server.py
   ```

4. 浏览器打开 `http://127.0.0.1:8765`。保持 Vivado 打开。网页服务默认连接本机桥接端口 `8766`。

无需重新生成 bit 文件来使用网页；如果板上仍是旧阈值程序，应先下载已经生成的新版程序。网页不会自动烧录、复位或接管另一个 JTAG 会话；没有桥接或设备时明确显示未连接，不生成模拟读数。

## 操作

- 多选上行和下行外呼，点击“登记所选外呼”：一次提交所有位，150 ms 后自动回零，释放后 FPGA 登记请求。
- 点击“取消所选请求”：一次提交所选位，保持 3500 ms，超过 FPGA 的 3000 ms 长按阈值后自动释放。只取消所选方向的外呼，不取消轿厢内选。
- 操作期间禁止叠加另一组手势，并在释放后保留 50 ms 消抖余量。网页关闭或 Python 服务中断不会取消 Vivado 中已安排的释放计时。
- “触发报警”置 `vio_alarm=1`；“释放 VIO 报警输入”只置回 0，仍需板上 K2+K1 解除报警锁存。当前 VIO 没有远程解除或内选输入，网页不伪造这些能力。
- “立即释放全部 VIO 外呼按钮”将两个按住电平归零；未达长按阈值会按短按登记，不等于取消所有请求。
- 读取周期为一次请求完成后等待 500 ms；展示两梯实际楼层、服务方向、门阶段、三类请求与待停集合。网页通信延迟不影响 FPGA 自己的弱光刷新。
- 网页操作期间不要在 VIO 面板同时改同一输出，也不要在同一 Vivado 会话执行耗时综合/实现命令；Tcl 事件循环被阻塞时自动释放和状态读取也会延后。

若另一个程序占用端口，可设置 Tcl 的 `::env(ELEVATOR_VIO_PORT)` 再加载脚本，Python 使用 `--bridge-port` 指定相同端口；HTTP 端口可用 `--port` 修改。

## 验证

```bash
python3 -m unittest discover -s web/tests -v
tclsh tb/test_vio_buttons.tcl
```

自动测试使用 Tcl 硬件 API 替身，但运行真实的 socket 桥接及 Python HTTP 服务，检查多位掩码、3.5 秒保持、自动释放、客户端断开、并发拒绝、状态解码、报警锁存、非法输入和同源限制。实机联调需上述 Vivado 会话及板卡，替身测试不能证明 JTAG 或板上实际运行状态。
