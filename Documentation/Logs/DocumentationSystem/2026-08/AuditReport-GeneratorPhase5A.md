# Audit Report — Generator Phase 5A

> 日期：2026-08-24
> 范围：Phase 4 遗留问题清理（依赖真值验证 / ADR 元数据规范化 / ActiveTasks 单一来源 / 知识完整性校验 / 生成器集成）
> 约束遵守：未修改 Swift 业务实现；未根据代码依赖自动覆盖模块 dependencies；未将 Warning 升级为 CI Failure

---

## 1. 5A-1 Dependency Truth Validation

### 新增：`check_dependencies.py`（advisory）

- 解析 `SharedLibraries/*/Package.swift` 的 `.package(path:)` 依赖，映射为模块级代码依赖证据；
- 与 `Modules/*/Status.md` 的 `dependencies` 对比，生成 `Generated/DependencyAudit.md`；
- 分类：**Confirmed**（文档声明 + 代码证据）/ **Documentation-only**（文档声明无代码证据，可能是架构/产品依赖）/
  **Possible Missing**（有代码证据文档未声明，advisory）/ **Unknown**（无 package 证据）；
- **不自动改写任何文件**；SharedLibraries 缺失时降级为「无代码证据」而非报错；退出码恒 0。

实际输出：6 条 Possible Missing / 2 条 Unknown 提示（如 SpaceCalculator、OpenMathInk 无对应 package 证据），全部为 advisory。

## 2. 5A-2 ADR Metadata Normalization

### ADR Front Matter

6 份 ADR 统一增加 front matter：

```yaml
---
id: ADR-004
status: Adopted
modules:
  - SurfaceRuntime
  - SpaceCalculator
---
```

### 移除静态映射

- `generate_index.py` 的 `MODULE_ADR_MAP` 已删除；
- Related ADR 由 ADR front matter `modules` 字段反推（`generator_common.load_adrs` + `module_to_adrs`）；
- 新增 ADR 只需维护 ADR 自身 front matter，无需改 Python。

## 3. 5A-3 ActiveTasks Single Source

- `AI/ActiveTasks.md` 重构为**单一事实来源**：front matter 含 `tasks`（21 项：module/task/priority/status/note）与 `blocked`（3 项：module/reason）；
- **正文表格已删除**（不再双维护）；正文仅保留说明；
- 生成器 `render_focus` 输出 High Priority（status=Active 的任务）与 Blocked；无 front matter 时回退表格提取（兼容）。

## 4. 5A-4 Knowledge Integrity Check

### 新增：`check_knowledge_integrity.py`

| 检查项 | 结果 |
|--------|------|
| ADR id 唯一 | 通过（6 份无重复） |
| ADR status 白名单 | 通过（全部 Adopted） |
| ADR modules 引用存在模块 | 通过 |
| Status.md dependencies 引用存在模块 | 通过（14 模块） |
| ActiveTasks module 引用存在模块 | 通过（缺省 module = 全局任务不检查） |

违规时返回非零（供 CI / Hook 阻止）。

## 5. 5A-5 Generator Integration

`generate_all.py` 流程升级为 8 步：

```text
check_documentation → check_knowledge_integrity → roadmap → dashboard
→ ai_context → dependency_graph → dependency_audit → index
```

- Schema / 非法引用 / 生成失败 → 非零终止；
- Dependency Audit（advisory）恒 0，不阻止。

## 6. 验证结果

| 项 | 结果 |
|----|------|
| `python3 Documentation/Generator/generate_all.py` | **exit 0**，8 步全 ✓ |
| ADR 静态映射移除 | ✅（generate_index.py 无 MODULE_ADR_MAP） |
| ActiveTasks 双维护消除 | ✅（正文表格删除，单一 front matter） |
| dependency references 全部合法 | ✅（check_knowledge_integrity 通过） |
| DependencyAudit 生成 | ✅（`Generated/DependencyAudit.md`） |
| 连续两次生成无 diff | ✅（确定性保持） |
| AI Context | High Priority 4 项 / Blocked 3 项 / ADR 摘要含 Modules ✅ |

## 7. 已知限制 / 后续

1. **Package→Module 映射**（`check_dependencies.py` 的 `PACKAGE_TO_MODULE`）为人工维护推导表，与
   `repository_module_map.json` 存在信息重复；后续可合并为单一数据文件。
2. **代码依赖证据仅取 `.package(path:)`**：未解析 target 级 product 依赖（如引用相同 package 内 target）；
   误报率有限且为 advisory，可接受。
3. **ActiveTasks `note` 字段**用于保留旧说明信息；若后续字段变化，需同步更新 schema 文档与生成器。
4. **`__pycache__`** 由 Python 导入生成：已通过 `Generator/.gitignore`（`__pycache__/`、`*.pyc`）排除，避免漂移误报。
