# 2026-08-24 — Foundation Capability Signal（Phase 6.2.1C）

> 日期：2026-08-24
> 范围：Knowledge Map 区分底层能力（Provider）与消费层（Consumer），Foundation 节点标题加 ◆ Signal
> 依据 Phase 6.3 日志规则：本文档直接写入 `Documentation/Logs/DocumentationSystem/2026-08/`
> 约束遵守：未改 Swift 代码 / Version-aware 规则 / Dependency 语义 / radial 布局 / 信息架构

---

## 1. 架构审计（证据驱动分类）

依据：`Knowledge/ArchitecturePrinciples.md`（§7 能力归属、分层）、各模块 `Design.md`（Purpose/ArchitectureIdea）。

| Module | role | 证据（Design/原则） |
|--------|------|--------------------|
| MathEngine | **foundation** | "为 Plane、Solid、Notebook 等上层提供精确符号数学语义，是…共享的数学事实来源" |
| GeometryKernel | **foundation** | "提供维度感知的数学几何基础…服务于 Plane 与 Solid" |
| SamplingEngine | **foundation** | "把几何定义转换为可靠样本，为 2D/3D 渲染与导出提供数学证据" |
| SurfaceRuntime | **foundation** | "为 Solid 计算器与后续导出提供统一渲染基础" |
| PlaneCalculator | consumer | 2D 数学工作台（对标 GeoGebra），消费 MathCore/采样/渲染分层 |
| SpaceCalculator | consumer | 3D 数学世界，消费 SurfaceRuntime V3 / Geometry |
| Notebook | consumer | "组合层…不拥有数学实现…组合呈现基础计算器工件" |
| ArtisticModeling | consumer | "扩展计算器消费基础工件…ArtisticSampling 只消费已验证数学采样" |
| MathInput / CommandSystem / WorkspaceInfrastructure / DocumentAndExport / HomeAndTheme / OpenMathInk | **unknown** | 中间层/服务层/生态工具，文档未确立 foundation 或 consumer 归属；未写 metadata |

规则：不按名字或依赖数量猜测；证据不足 → `unknown`（不写 `architecture_role`）。**4 foundation / 4 consumer / 6 unknown。**

## 2. Metadata（Status.md front matter）

在 8 个确认模块的 `Status.md` 增加：

```yaml
architecture_role: foundation    # 或 consumer
```

Unknown 模块不写（integrity 视为 unknown）。

## 3. Generator / Validation

- `generate_dashboard_data.py`：`modules[]` 与 `developmentNodes[]` 输出 `architectureRole`（缺省 → `"unknown"`）；
- `check_knowledge_integrity.py`：新增 `check_architecture_roles`——`architecture_role` 取值限
  `{foundation, consumer, unknown}`，违规 exit 非零；
- 连续两次 `generate_all.py` → 无 diff。

## 4. Dashboard Signal

- Foundation 节点标题前显示中性蓝灰 `◆`（`.km-node-signal`，`#64748b`，**非红黄绿**）；
- Consumer / Unknown 节点不显示；
- Detail Panel：Foundation 节点标题下显示轻量标签 `Foundation Capability`（`.node-role-tag`）；Consumer 无；
- Signal 与 progress 颜色完全独立：`◆ Surface Runtime / V3 · 35%`，边框仍按 35% 红→黄→绿插值；
- 前端未硬编码模块名单（仅按 `architectureRole === 'foundation'` 判定）。

## 5. Validation

| 项 | 结果 |
|----|------|
| 分类输出（dashboard-data.json） | ✅ foundation=[GeometryKernel,MathEngine,SamplingEngine,SurfaceRuntime]；consumer=[ArtisticModeling,Notebook,PlaneCalculator,SpaceCalculator]；unknown=其余 6 |
| `check_knowledge_integrity.py` | ✅ exit 0（含 architecture_role 白名单） |
| 连续两次 `generate_all.py` | ✅ 无 diff |
| 冒烟测试（DOM shim） | ✅ MathEngine/SurfaceRuntime 节点有 ◆；Notebook(MathInput 无 ◆；MathEngine 详情含 Foundation Capability，Notebook 详情无 |
| `node --check` / 服务器四资源 | ✅ 通过 / HTTP 200 |
| 未影响项 | ✅ progress 颜色、radial 布局、dependency 语义、version-aware、信息架构未改动 |

## Files Changed

- `Modules/{MathEngine,GeometryKernel,SamplingEngine,SurfaceRuntime,PlaneCalculator,SpaceCalculator,Notebook,ArtisticModeling}/Status.md`（`architecture_role`）
- `Documentation/Generator/generate_dashboard_data.py`（`architectureRole` 输出）
- `Documentation/Generator/check_knowledge_integrity.py`（`check_architecture_roles`）
- `Documentation/Dashboard/dashboard.js`（◆ Signal + Detail 标签）、`dashboard.css`（`.km-node-signal` / `.node-role-tag`）、`README.md`

## Remaining / Notes

- 6 个 unknown 模块（MathInput/CommandSystem/WorkspaceInfrastructure/DocumentAndExport/HomeAndTheme/OpenMathInk）：
  若后续设计文档确立其能力归属，补写 `architecture_role` 即可自动进入 ◆/无 ◆ 体系（无需改前端）。
