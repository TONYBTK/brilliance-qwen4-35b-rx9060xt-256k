# Brilliance + Qwen4-35B-A3B（256K）在 AMD RX 9060 XT 16GB Windows 上的部署与实测

在 **单卡 AMD Radeon RX 9060 XT 16GB（RDNA4 `gfx1200`）+ 32 GB 内存 Windows 11** 环境下，基于 [adamczhang/Brilliance](https://github.com/adamczhang/Brilliance) `v2026.12.18-r2` 部署 `Qwen4-35B-A3B-Uncensored`（`IQ4R-V4` + `DFlash2`）并跑满 **256K（`262,144`）上下文** 的配置参数、部署步骤与四轮实测数据。

> 所有配置文件与脚本均已移除本机绝对路径，使用 `<BRILLIANCE_DIR>` 和 `<MODELS_DIR>` 作为占位符，下载后按自己机器的实际目录替换即可。

## 核心结论

- **最终定版**：`profiles/qwen4-uncensored-256k-turbo.yaml`（`i8` + `kv-streaming: 49152` + `host-pool-mib: 7488` + `checkpoint-slots: 2` + `vision-tower-placement: ram` + `RADIANCE_HC_QUANT_E4M3=1` + 无损耦合自适应草稿）。
  - 注：`benchmarks/results.csv` 的四轮纯文本速度基准采集自 `host-pool-mib: 7552` / `checkpoint-slots: 8` / `vision-tower-placement: disk`；后续实测传图时发现 `disk` 模式在多开软件导致可用内存不足时会触发临时 Pin OOM，因此定版已改为 **`vision-tower-placement: ram`** + **`checkpoint-slots: 2`** + **`host-pool-mib: 7488`** 并完成真图识图验证（`0 B` 磁盘专家回退）。
- **短文本生成（`T=1.0`，关闭 thinking）**：`117.3` 至 `213.1 tok/s`（`2K_warm`: **`135.7 tok/s`**、代码: **`162.5 tok/s`**、数学: **`175.7 tok/s`**、JSON: **`213.1 tok/s`**）。
- **长文冷启动解码（大海捞针全部 3/3 命中）**：`33K` **`98.6`**、`81K` **`94.8`**、`170K` **`84.1`**、`240K` 短答 **`74.4 tok/s`**（TTFT `66.28 s`）、`240K` 连写 200 tokens **`63.2 tok/s`**（TTFT `66.48 s`）。
- **关键反转**：相比 `i4r` 无流式极速版，**`i8` + `kv-streaming: 49152`** 把 KV 流式镜像到宿主内存后，显存 KV 占用反而从 `1.56 GiB` 降到 `783 MiB`，**腾出显存多常驻 `+847` 个路由专家**（`5,456` vs `4,609`），在拿到近无损 `i8` 精度的同时，几乎所有测试项的生成速度反超 `i4r`。
- **稳定性**：`0` 告警、`0 B` 磁盘专家回退、稳态剩余显存 `307.33 MiB`、优雅停机退出码 `0`。

```mermaid
flowchart LR
    A["i8 基线 · 2K热 75.9 / 240K长 62.1"] --> B["i4r 组2 · 2K热 93.3 / 240K长 69.1"]
    B --> C["i4r 极速版 (无流式+E4M3+耦合) · 2K热 131.3 / 240K长 57.4"]
    C --> D["i8 极速版 (流式49K+E4M3+耦合) · 2K热 135.7 / 240K长 63.2"]
```

## 目录结构

| 路径 | 说明 |
| :--- | :--- |
| `profiles/qwen4-uncensored-256k-turbo.yaml` | 定版 `i8` 极速版配置（主力推荐） |
| `profiles/qwen4-uncensored-256k-i4r.yaml` | 第 2 轮 `i4r` 组 2 对照配置 |
| `profiles/qwen4-uncensored-256k.yaml` | 第 1 轮 `i8` 基线对照配置 |
| `scripts/start-brilliance-256k-i8.bat` | 一体化启动脚本（`8082` API + `8338` 仪表盘，不自启浏览器，关窗优雅停机） |
| `benchmarks/results.csv` | 四轮全部 36 条实测请求的原始结构化数据 |
| `benchmarks/summary.md` | 资源分配、稳定性、同口径 11 项对照与上游 PR `#630` 精度表 |

## 测试环境与模型

| 维度 | 配置 |
| :--- | :--- |
| **操作系统** | Microsoft Windows 11 专业版 |
| **CPU** | 13th Gen Intel Core i5-13600KF（无核显） |
| **内存** | `31.84 GiB`（Windows DXGI 共享预算 `15.17 GiB`） |
| **GPU** | AMD Radeon RX 9060 XT 16 GB（RDNA4 `gfx1200`，PCI `bus: 3`，实测 PCIe `H2D 26.5 GB/s` / `D2H 26.3 GB/s`） |
| **推理引擎** | [Brilliance `v2026.12.18-r2`](https://github.com/adamczhang/Brilliance/releases/tag/v2026.12.18-r2)（commit `39bbdcf`，内含 `radiance v2.10.1`、`ROCm 10.2.0`） |
| **模型仓库** | [davetha/Qwen4-35B-A3B-Uncensored-Radiance-IQ4R-V4-DFlash2](https://huggingface.co/davetha/Qwen4-35B-A3B-Uncensored-Radiance-IQ4R-V4-DFlash2) |
| **模型文件** | `qwen4-35b-a3b-uncensored-iq4r-v4-df2.rad`（`42,790,420,480` 字节 / `39.85 GiB`） |
| **SHA-256** | `7f14daffec93b70b87ea8799400ec92ddfc0253b06837bd73f38fc2d439ead04` |

## 部署步骤

### 1. 解压与校验 Brilliance

1. 从 [Releases](https://github.com/adamczhang/Brilliance/releases/tag/v2026.12.18-r2) 下载 `Brilliance-2026.12.18-r2-39bbdcf-win64.zip` 并核对 SHA-256：`6f6d246ee621726dca33999d83112739a26b73ef2b6157729cf924691788fe89`。
2. 解压到 `<BRILLIANCE_DIR>`，按 `MANIFEST.json` 校验受控文件（实测 `3,080` 个文件 `missing=0`、`mismatch=0`）。
3. **避坑提示**：`v2026.12.18-r2` 仍存在 [Issue #39](https://github.com/adamczhang/Brilliance/issues/39)（16 GB 卡直接套用自带 `qwen4-35b-1card-16g` 可能蓝屏）与 [Issue #38](https://github.com/adamczhang/Brilliance/issues/38)，建议使用本仓库按 Windows Pin 护栏定制的 YAML。

### 2. 下载模型并校验哈希

将 `qwen4-35b-a3b-uncensored-iq4r-v4-df2.rad` 下载至 `<MODELS_DIR>`，并核验字节数（`42,790,420,480`）与 SHA-256（`7f14daffec93b70b87ea8799400ec92ddfc0253b06837bd73f38fc2d439ead04`）。

### 3. 核验 Windows Pin（页锁定）内存护栏

运行 `<BRILLIANCE_DIR>\bin\radiance.exe --machine-report --json` 查看本机实报上限。本机 `31.84 GiB` 内存下：

| 指标 | 实测值 | 说明 |
| :--- | :---: | :--- |
| `shared_budget` | `15.17 GiB` | Windows DXGI 硬顶；超过后可能触发 `hipError 719` 或挂死 |
| `proc_pin_cap` | `13.17 GiB` | Brilliance 扣除 `2.00 GiB` 安全边际后的单进程护栏 |
| `staging_reserve` | `1.00 GiB` | 报告中的 staging 预留估值 |
| `pin_room` | `12.17 GiB` | 规划器检查线；超限会直接拒启 |
| `floor` | `6.00 GiB` | Windows 可用内存最低下限 |

注意：`vision-tower-placement: disk` 在纯文本空闲时不常驻，但处理图片时需临时动态 Pin 约 `854 MiB` 并实时核验可用内存 `>= 6.00 GiB`；若日常同时多开浏览器等软件导致可用内存跌破 `6.84 GiB`，传图会报 `insufficient host memory to pin the vision tower (out of memory)`。因此定版已改为 **`vision-tower-placement: ram`**（启动时一次性常驻，启动瞬间建议关闭大内存浏览器以保留约 `23.2 GiB` 可用内存过准入检查，启动完成后即可任意多开且传图不再 OOM）。

### 4. 放入配置并执行 `-Advise` 前置检查

1. 将 `profiles/*.yaml` 复制到 `<BRILLIANCE_DIR>\user\profiles\`，并把 `model:` 中的 `<MODELS_DIR>` 改为实际目录（YAML 中建议用 `/`）。
2. 务必使用 **Windows PowerShell 5.1（`powershell.exe`）** 而非 `pwsh 7`：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File <BRILLIANCE_DIR>\serve.ps1 qwen4-uncensored-256k-turbo -Advise -Bus 3
```

确认规划结果为 `admitted` 且磁盘回退专家为 `0 B`。

### 5. 启动服务与 Dashboard

1. 修改 `scripts/start-brilliance-256k-i8.bat` 中的 `<BRILLIANCE_DIR>`（及多卡场景下的 `-Bus` 编号），确保保存为 **UTF-8 无 BOM + Windows `CRLF`**。
2. 双击启动后会同时拉起：
   - API 端点：`http://127.0.0.1:8082/v1/chat/completions`（兼容 OpenAI）与 `http://127.0.0.1:8082/v1/messages`（兼容 Anthropic）
   - 简易聊天窗 / 监控仪表盘：`http://127.0.0.1:8338/`（不会自动弹出浏览器）
3. 直接点击控制台右上角 `[X]` 或按 `Ctrl+C` 均可优雅停机并清理 `8338` 后台进程（空闲收尾约 `0.3` 至 `0.5 s`；`240K` Prefill 计算中建议先按 `Ctrl+C`）。

## 关键加速杠杆说明

参考社区在同款 RX 9060 XT 16 GB 上的实测记录（如 [Martin1255/Swift-Qwen4-35B-A3B-IQR-Radiance](https://huggingface.co/Martin1255/Swift-Qwen4-35B-A3B-IQR-Radiance)），在本机落地的两项核心开关将 `2K_warm` 从 `75.9` 拉升至 `135.7 tok/s`（`+78.8%`）：

1. 环境变量 `RADIANCE_HC_QUANT_E4M3=1`。
2. 无损耦合自适应草稿：`num-speculative-tokens: 7`、`draft-window: fixed`、`draft-coupling: on`、`draft-verify: token`、`draft-depth: adaptive`、`draft-depth-stop: 0.8`、`draft-depth-lawless: 3`。

## 踩坑速查

- **`pwsh 7` 报错 `no HIP device on PCI bus 3`**：`serve.ps1` 须用 `powershell.exe`（Windows PowerShell 5.1）启动。
- **首次运行提示 `Run serve.ps1 -Setup`**：启动参数加 `-NoPrompt` 跳过首次等待。
- **`http://127.0.0.1:8338/` 拒绝连接**：`serve.ps1` 默认只启 `8082` API，需搭配 `dashboard.py --port 8338 --observe 8082`（已集成进本仓库 `.bat`）。
- **传图报错 `insufficient host memory to pin the vision tower (out of memory)`**：`vision-tower-placement: disk` 传图瞬间需要动态 Pin `854 MiB` 且实时检查剩余可用物理内存不得低于 `6.00 GiB`。改为 `vision-tower-placement: ram` + `checkpoint-slots: 2` + `host-pool-mib: 7488`，启动前先腾出约 `23.2 GiB` 可用内存（例如先暂关浏览器），启动成功后视觉塔常驻内存、后续传图不再触发动态 Pin OOM。
- **`.bat` 异常跳转或引号错误**：保存为 `CRLF` 换行，且不要在 `cmd.exe` 的 `powershell -Command` 内使用 `\"` 嵌套转义。

## 实测数据速览

完整 36 条数据见 [`benchmarks/results.csv`](./benchmarks/results.csv)，资源与精度对照见 [`benchmarks/summary.md`](./benchmarks/summary.md)。

| 关键场景 | ① `i8` 基线 | ② `i4r` 组 2 | ③ `i4r` 极速版 | ④ `i8` 极速版（定版） |
| :--- | :---: | :---: | :---: | :---: |
| **`2K_warm`** | `75.9 tok/s` | `93.3 tok/s` | `131.3 tok/s` | **`135.7 tok/s`** |
| **`short_code_T1`** | — | — | `157.3 tok/s` | **`162.5 tok/s`** |
| **`short_json_T1`** | — | — | `205.3 tok/s` | **`213.1 tok/s`** |
| **`240K_cold`（短答）** | `64.9 tok/s` | `65.9 tok/s` | `70.1 tok/s`（`53.97 s`） | **`74.4 tok/s`**（`66.28 s`） |
| **`240K_gen200`（长答）** | `62.1 tok/s` | `69.1 tok/s` | `57.4 tok/s`（`54.15 s`） | **`63.2 tok/s`**（`66.48 s`） |
| **启动告警 / 稳态余显存** | `3` / `58.02 MiB` | `2` / `156.99 MiB` | `0` / `167` 至 `303 MiB` | **`0` / `307.33 MiB`** |
