# eMathica Export Workspace UI Design

## 1. Design Goal

Export 不设计成普通设置窗口。

目标：

> 让用户选择数学内容的表现形式。

Export 是一个作品处理空间。

---

# 2. Overall Layout

```
┌──────────────────────────────┐
│                              │
│          Blur Background     │
│                              │
│  Object Stack     Settings   │
│                              │
│                              │
└──────────────────────────────┘
```

背景：

当前作品或 Gallery 背景模糊。

---

# 3. ExportSession

定义：

```
ExportSession
```

负责维护：

```
selectedObjects

exportPlans

previewState

progress

result
```

Export UI 不直接操作 Exporter。

流程：

```
选择对象

↓

ExportSession

↓

ExportPlan

↓

Exporter
```

---

# 4. Export Target

导出不直接选择格式。

增加：

```
Export Target
```

例如：

```
文档

视频

图片

分享

原始文件
```

系统根据目标推荐：

例如：

Word:

```
APNG
GIF
静态图片
```

视频：

```
MOV
```

图片：

```
PNG
SVG
```

---

# 5. Object Selection

Export 前：

扫描：

```
Notebook
Project
Scene
Objects
```

生成：

```
Export Objects
```

---

# 6. Object Gallery

不要使用卡片。

采用：

```
Preview Image

Object Name

Supported Export
```

例如：

```
       曲面


       z=x²+y²


       PNG SVG MOV
```

---

# 7. Selection Behavior

## 单击

选择对象。

不打开。

---

## 双击

进入对象导出设置。

---

## 多选

多个对象：

```
A ✓
B ✓
C ✓
```

双击其中一个：

进入：

```
Batch Export Mode
```

---

# 8. Batch Export Stack

多个对象聚合：

左侧：

```
┌─────────┐
│ Object A│
├─────────┤
│ Object B│
├─────────┤
│ Object C│
└─────────┘
```

类似 macOS 文件堆栈。

右侧：

公共设置。

例如：

```
Format

Resolution

Background

Quality
```

---

# 9. Single Object Export

单对象：

左侧：

```
Object Preview
```

右侧：

```
Export Settings
```

---

# 10. Animation Export

如果对象具有：

```
ExportCapability.animation
```

展开动画设置。

---

流程：

```
选择对象

↓

检测参数

↓

显示 Animation Planner
```

---

# 11. Animation Preview

动画导出流程：

```
选择时间轴

↓

设置固定参数

↓

预览动画

↓

确认导出
```

必须支持：

- 播放预览；
- 时间轴检查；
- 参数检查。

---

# 12. Slider Animation Configuration

显示：

```
Timeline Parameters:

a 0────10

b 1────5
```

用户选择：

```
Timeline:

● a


Fixed:

b = 3
```

---

# 13. Animation Composition Mode

多对象动画：

支持：

```
同步模式

独立模式

组合模式
```

例如：

对象 A：

```
a(t)
```

对象 B：

```
θ(t)
```

可以选择：

- 共用时间轴；
- 独立动画；
- 合成为一个输出。

---

# 14. Multiple Animation Objects

支持：

多个对象分别配置：

```
Object A

Timeline:
a


Object B

Timeline:
θ
```

未来可支持：

同步时间轴。

---

# 15. Export Representation

不要绑定具体格式。

内部：

```
Static Artifact

Dynamic Artifact
```

---

静态：

```
PNG
SVG
```

动态：

```
GIF
APNG
MOV
```

根据目标选择。

---

# 16. Document Export Integration

Notebook 导出：

对象：

```
Static Object

→ PNG/SVG


Dynamic Object

→ Animation Artifact
```

最终嵌入：

```
PDF
DOCX
Markdown
```

---

# 17. Design Principle

Export UI 不负责：

- 渲染；
- 文件生成；
- 参数计算。

只负责：

```
选择对象

↓

选择表现形式

↓

生成 ExportPlan
```
