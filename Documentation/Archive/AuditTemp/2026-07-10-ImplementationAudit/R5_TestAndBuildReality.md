# Test And Build Reality

## 1. Commands Executed

### SharedLibraries

```bash
cd SharedLibraries/EMathicaMathCore && swift test
cd SharedLibraries/EMathicaMathInputKit && swift test
cd SharedLibraries/EMathicaWorkspaceKit && swift test
cd SharedLibraries/EMathicaFormulaDisplayKit && swift test
cd SharedLibraries/EMathicaDocumentKit && swift test
cd SharedLibraries/EMathicaThemeKit && swift test
cd SharedLibraries/EMathicaHomeFeature && swift test
```

### App Builds

```bash
xcodebuild -project 'eMathica/eMathica.xcodeproj' -scheme 'eMathica' -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/emathica_audit_dd CODE_SIGNING_ALLOWED=NO build
xcodebuild -project 'OpenMathInkCollector/OpenMathInkCollector/OpenMathInkCollector.xcodeproj' -scheme 'OpenMathInkCollector' -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/openmathinkcollector_audit_dd CODE_SIGNING_ALLOWED=NO build
```

## 2. Results

| Repo / Package | Result | Evidence |
| --- | --- | --- |
| `EMathicaMathCore` | pass | `swift test` 通过，335 tests |
| `EMathicaMathInputKit` | pass | `swift test` 通过，88 tests |
| `EMathicaWorkspaceKit` | pass | `swift test` 通过，32 tests |
| `EMathicaFormulaDisplayKit` | pass | `swift test` 通过，114 tests |
| `EMathicaDocumentKit` | pass | `swift test` 通过，但仅 1 test |
| `EMathicaThemeKit` | pass | `swift test` 通过，3 tests |
| `EMathicaHomeFeature` | pass | `swift test` 通过，但仅 1 test |
| `eMathica` app | build pass | `** BUILD SUCCEEDED **` |
| `OpenMathInkCollector` app | build pass | `** BUILD SUCCEEDED **` |
| `OpenMathInkDataset` | not applicable | 未发现可执行工程或测试 |
| `eMathica-Hub` | not applicable | 未发现可执行工程或测试 |

## 3. Test Quality Reality

### 3.1 Stronger Areas

1. `EMathicaMathCore`
   - 数值求值、语义/采样、空间数学已有较多行为测试
   - 是当前共享库中测试最像“真实行为验证”的区域

2. `EMathicaFormulaDisplayKit`
   - 公式排版渲染测试较多
   - 可视作相对成熟的独立基础模块

3. `EMathicaMathInputKit`
   - 结构化编辑核心与会话层测试明显强于 Home/Document

### 3.2 Weak Areas

1. `EMathicaDocumentKit`
   - 当前只有导入级测试
   - 没有真正覆盖 create/load/save/migration/corruption

2. `EMathicaHomeFeature`
   - 当前只有导入级测试
   - 没有覆盖 recent projects/create/open/rename/delete

3. `eMathica` app target
   - 本轮只验证了 build
   - 没有执行 `eMathicaTests` / `eMathicaUITests`

4. `OpenMathInkCollector`
   - 本轮只验证了 build
   - 未发现独立测试 target 证据

## 4. Coverage Gaps By Critical Capability

| 能力 | 覆盖现实 |
| --- | --- |
| Project create/open/save/delete/rename | 缺少真正行为测试 |
| `.emathica` 文件损坏恢复 | 未见测试 |
| Preview 生成一致性 | 未见专门测试 |
| Plane legacy vs semantic 路径一致性 | 未见系统测试 |
| Space 3D 交互与 hit test | 未见足够测试 |
| Collector draft/save/export | 未见自动化行为测试 |

## 5. Build / Test Blockers Observed

本轮没有遇到“必须改代码才能通过”的阻塞。

观察到的现实限制：

1. App 层仅做 build，未继续跑 UI tests
   - 原因：本任务重点是只读实现审计与链路现实图，不需要为了 UI tests 配置更多 simulator 交互

2. Dataset / Hub 无可运行工程
   - 不是失败，而是仓库现实如此

## 6. Warnings Worth Recording

### `EMathicaMathCore`

构建输出中可见若干低级别警告，例如：

- `ExprSerializer.swift` duplicated handled case 提示
- 若干 `public` 冗余修饰符警告

判断：

- 这些不是当前功能闭环阻塞
- 但说明 Core 仍存在一定代码卫生债务

