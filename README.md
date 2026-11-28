# 展构 · BoothLab

**面向校园社团活动的 HarmonyOS 展位空间设计与成果交付工具**

BoothLab 用于校园社团招新、活动展示和展位布置。在本机选择模板，按真实尺寸布置物件，在二维画布上检查布局，保存并比较多份方案，最后导出布局图和物料清单。**V1.5.1 FinalPolish** 是最终产品源码版本。HarmonyOS 应用内部版本为 **1.0.0**（versionCode 1000000）。

## 产品展示

| 方案库 | 方案比较 | 物料清单 | PNG 导出设置 |
| --- | --- | --- | --- |
| <a href="docs/screenshots/v1.5.1/plan-library.png"><img src="docs/screenshots/v1.5.1/plan-library.png" width="175" alt="方案库与展位缩略图"></a> | <a href="docs/screenshots/v1.5.1/plan-comparison.png"><img src="docs/screenshots/v1.5.1/plan-comparison.png" width="175" alt="两份方案的缩略图与数据差异"></a> | <a href="docs/screenshots/v1.5.1/material-inventory.png"><img src="docs/screenshots/v1.5.1/material-inventory.png" width="175" alt="可筛选的十类物料清单"></a> | <a href="docs/screenshots/v1.5.1/export-settings.png"><img src="docs/screenshots/v1.5.1/export-settings.png" width="175" alt="三档 PNG 尺寸与导出选项"></a> |

| 横屏设计报告 | 实际导出的 3600 × 2700 布局图 |
| --- | --- |
| <a href="docs/screenshots/v1.5.1/design-report-landscape.png"><img src="docs/screenshots/v1.5.1/design-report-landscape.png" width="420" alt="横屏报告双栏与分类累计面积"></a> | <a href="docs/screenshots/v1.5.1/layout-export.png"><img src="docs/screenshots/v1.5.1/layout-export.png" width="420" alt="按真实尺寸排列的十类展位物件俯视图"></a> |

点击图片可查看原尺寸。另有[竖屏设计报告](docs/screenshots/v1.5.1/design-report-portrait.png)和[带预留区告警的草稿 PNG](docs/screenshots/v1.5.1/draft-with-warnings.png)。图像来自 API 17 Phone 模拟器的真实运行与文件保存。[公开证据与候选来源](docs/screenshots/v1.5.1/README.md)

## 从建案到导出

| 环节 | 功能 |
| --- | --- |
| 建案与选物 | 选择 600 × 400 cm 的标准型或转角型展位，开放边、围挡及预留区各有区别。目录提供六个分类、十类带厘米尺寸的物件。 |
| 编辑与检查 | 添加、选择、拖动、按 90° 旋转和删除，支持 50 步撤销与重做。越界操作会被拒绝，物件重叠与预留区占用会显示可定位的提示。 |
| 查看与横屏 | 100%–250% 缩放、平移、全图与物件聚焦。真实横屏工作台继续使用同一编辑会话，切换方向时保留方案与撤销重做历史。 |
| 保存与管理 | 方案库支持缩略图、搜索、排序、重命名、复制、打开与确认删除。使用 Preferences 保存到本机，支持主备快照及异常恢复。 |
| 比较与分析 | 并排比较方案及数值差。设计报告汇总面积、二维去重占地、占地率、重叠面积与预留区占用，并展示分类图表和布局问题。 |
| 统计与交付 | 按名称或分类筛选物料，查看数量、尺寸及面积。经系统文件选择器保存三档 PNG（1200 × 900、2400 × 1800、3600 × 2700）或 UTF-8 BOM CSV 完整物料清单。PNG 可显示告警区域、编号图例与未保存草稿标记。 |

## 技术架构

~~~mermaid
flowchart TD
  Ability["EntryAbility / EditorWindowSession"] --> Index["ArkUI Index"]
  Index --> Editor["EditorWorkspace / Viewport"]
  Index --> Library["PlanLibrary / 方案管理 / 方案比较"]
  Index --> Repo["PlanRepository"]
  Index --> Analysis["PlanAnalysis"]
  Index --> Report["PlanReport"]
  Editor --> Controller["EditorController"]
  Controller --> Geom["GeometryEngine"]
  Controller --> Validate["LayoutValidator"]
  Controller --> History["HistoryManager"]
  Library --> Thumb["PlanThumbnail"]
  Editor --> Visuals["ObjectVisuals / 共享 Canvas 绘制"]
  Thumb --> Visuals
  Visuals --> Cache["ObjectImageAssets / PixelMap 缓存"]
  Loader["ObjectImageLoader"] --> Cache
  Repo --> Pref["PreferencesStore / 本地主备快照"]
  Analysis --> Geom
  Analysis --> Validate
  Analysis --> Inventory["MaterialInventory"]
  Analysis --> Report
  Report --> PNG["ExportRenderer / PNG"]
  Report --> CSV["InventoryCsv / CSV"]
  PNG --> Visuals
  Report --> Save["FileExportService"]
  Save --> Picker["系统 DocumentViewPicker"]
~~~

[历史架构与核心数据流](docs/ARCHITECTURE.md) · [课程需求追踪](docs/REQUIREMENTS_TRACEABILITY.md)

## 开发环境与快速开始

冻结环境为 DevEco Studio 5.0.13.240、HarmonyOS SDK 5.0.5.165（API 17）、OHPM 5.0.19、Hvigor 5.17.6 和 Hypium 1.0.21。工程采用 ArkTS、ArkUI、Canvas、PixelMap、Stage 模型和 Preferences。

~~~powershell
git clone https://github.com/xiaoyaoyou100/BoothLab.git
Set-Location BoothLab
~~~

1. 在 DevEco Studio 打开仓库根目录，配置 HarmonyOS API 17 SDK 并同步 OHPM 依赖。
2. 选择产品 **default**、模块 **entry** 和 **debug**，在 API 17 Phone 模拟器上运行。兼容设备请按目标环境配置调试签名。
3. 启动后新建方案，选择模板并添加物件，按布局提示调整后保存。从编辑器打开设计报告，或回方案库比较，再保存 PNG 或 CSV。

Windows 命令行可使用 DevEco Studio 随附的启动器，按安装位置替换下面的目录。HAP 构建包含 CompileArkTS。

~~~powershell
$devecoInstall = '<DevEco Studio 安装目录>'
$ohpm = Join-Path $devecoInstall 'tools\ohpm\bin\ohpm.bat'
$hvigor = Join-Path $devecoInstall 'tools\hvigor\bin\hvigorw.bat'
& $ohpm install
& $hvigor assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
& $hvigor test --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
~~~

[运行指南与签名说明](docs/GETTING_STARTED.md)

## 定稿验收

| 范围 | 冻结验收结果 |
| --- | --- |
| 自动化 | 默认 Hypium **279/279**，独立 Viewport **12/12**，合计 291 项通过。另行执行的隔离探针单独记账。 |
| 构建 | CompileArkTS 与 assembleHap 通过，冻结制品为 debug unsigned。 |
| API 17 Phone 模拟器 | 核心业务、横竖屏与编辑会话、显式保存与强停恢复通过。 |
| 文件导出 | 三档 PNG 均实际保存并独立解码。CSV 实际保存并独立解析，核对完整行、BOM 与 CRLF。 |

结果来自 V1.5.1 本地冻结验收。[测试入口与历史证据](docs/TESTING.md)

## 版本演进

| 版本 | 主要成果 |
| --- | --- |
| V1.0 | 课程核心工程，二维编辑、布局检查与持久化 |
| V1.1 | Canvas 建筑平面视觉 |
| V1.2 | ImageGen 物件美术升级 |
| V1.3 | 高清素材与真实横屏工作台 |
| V1.4 | 全局产品界面优化 |
| V1.5 | 方案管理、分析、比较与文件交付 |
| V1.5.1 | 物料、报告、交互和 PNG 成果最终定稿 |

## 团队

- **郑鑫越**负责空间编辑器、几何与布局检查、撤销重做、Canvas、视口与横屏、空间分析和报告、PNG 导出及最终集成。[xiaoyaoyou100](https://github.com/xiaoyaoyou100)
- **贾云翔**负责展位模板与目录、物件美术和共享渲染、方案库与管理、持久化与恢复、方案比较、物料与 CSV。[jiayunxiang123](https://github.com/jiayunxiang123)

成员职责、Git 署名及负责人验收分别记录。定稿开发由 Codex 辅助实施，物件美术使用 OpenAI ImageGen，V1.1 早期亦有 DeepSeek 辅助记录。本次源码发布由队长账号组织，包含 B 职责模块的团队集成。[成员职责与历史提交](docs/CONTRIBUTORS.md)

## 使用边界

- 面向两种内置展位模板和十类内置物件。ImageGen 素材服务于视觉表达，业务几何采用真实尺寸的二维矩形占地。立式海报架沿用 V1.2 素材。
- 布局检查采用教学规则。消防、建筑及工程安全认证需另行完成。极密布局可能为同类物件使用共享编号，图例汇总实际数量。
- 主要设备证据来自 API 17 Phone 模拟器，部分画面来自仅有报告图表刻度表达式差异的前一候选。定量 FPS、长期压力、物理手机与完整兼容矩阵尚未验证。
- 验收 HAP 为 debug unsigned。方案数据保存在本机，云端同步和多人实时协作未提供。

[验收范围与历史限制](docs/LIMITATIONS.md) · [软件需求说明书](软件需求说明书/软件需求说明书.docx)


## 许可证

仓库目前未声明许可证。
