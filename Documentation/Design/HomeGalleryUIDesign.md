# eMathica Home Gallery UI Design

## 1. Design Goal

eMathica 首页不是传统文件管理器，而是数学作品展示与创作入口。

核心理念：

> 让作品本身成为主角，而不是文件信息。

首页承担：

- 浏览已有数学作品；
- 快速进入作品；
- 管理项目；
- 创建新作品。

视觉语言：

- Apple Gallery / Finder 风格；
- 大面积作品预览；
- 模糊背景；
- 液态玻璃；
- 空间连续动画；
- 弱化文件管理感。

---

# 2. Overall Layout

## 页面结构

```
┌───────────────────────────────┐
│                               │
│             eMathica          │
│                               │
│          创建作品按钮          │
│                               │
│                               │
│ ┌───────────────────────────┐ │
│ │ 分类筛选                  │ │
│ │ 最近 平面 立体 建模 ...   │ │
│ │                           │ │
│ │                           │ │
│ │   ○       ○       ○       │ │
│ │                           │ │
│ │   ○       ○       ○       │ │
│ │                           │ │
│ └───────────────────────────┘ │
│                               │
└───────────────────────────────┘
```

---

# 3. Category Filter

顶部导航不是文件夹，也不是创作入口。

它是：

```
Category Filter
```

作用：

按照作品类型筛选。

例如：

```
最近使用
平面
立体
建模
音乐
数据
笔记
```

行为：

- 点击切换过滤视图；
- 不改变文件组织结构；
- 不代表用户目录。

---

# 4. User Folder System

新增：

```
User Folder
```

概念。

用户可以：

- 创建文件夹；
- 重命名；
- 删除；
- 置顶；
- 调整排序；
- 将作品加入文件夹。

示例：

```
我的作品

├── 教学案例
├── 曲面实验
├── 数学艺术
└── 临时项目
```

要求：

分类导航与用户文件夹完全分离。

关系：

```
Category Filter

        +

User Folder Organization

        ↓

Project Gallery
```

---

# 5. Gallery Presentation

## 5.1 Remove Card Design

禁止：

- 外框卡片；
- 独立圆角背景；
- 文件管理器风格。

当前：

```
┌─────────┐
│ 图片    │
├─────────┤
│ 名称    │
└─────────┘
```

改为：

```
      Preview Image


       Project Name

       Type · Date
```

---

# 5.2 Preview First Principle

作品封面优先级：

```
Preview Image
        >
Title
        >
Metadata
```

作品图片占主要视觉区域。

文字只辅助识别。

---

# 6. Project Preview System

## 6.1 Project Preview Asset

不要固定为：

```
preview.png
```

改为：

```
Project Preview Asset
```

支持未来：

```
preview.png

preview@2x.png

preview.animation

preview.3d
```

每个 `.emathica` 文件必须拥有：

```
project.json

preview.png

assets/
```

其中：

`Project Preview Asset`

作为：

- 首页缩略图；
- 文件预览；
- 分享预览。

---

# 6.2 Preview 更新规则

默认：

保存时更新。

但是支持：

```
Preview Mode:

○ 自动更新

● 固定封面
```

用户可以锁定封面。

例如：

第一次生成漂亮曲面后：

固定作为作品封面。

之后修改内容不影响首页展示。

---

# 7. Project State

定义项目状态：

例如：

```
正常

加载中

资源缺失

恢复失败

同步中
```

无论状态如何：

首页必须优先显示：

```
Project Preview Asset
```

避免异常退出后首页没有内容。

---

# 8. Background System

## 默认状态

背景：

- 数学纹理；
- 柔和渐变；
- 低对比度。

---

## 选中作品状态

使用：

```
当前作品 Preview

↓

Gaussian Blur

↓

作为背景层
```

形成：

- 空间感；
- 连续感；
- 作品沉浸。

---

# 9. Interaction Design

## 单击

作用：

进入 Preview Mode（作品预览模式）。

不打开计算器。

原因：

eMathica 首页主要用途：

- 浏览数学作品；
- 查看作品效果；
- 决定是否进入编辑。

预览是最高频操作，不应该经过"选择"状态。

## Preview Mode 定义

单击作品后：

不打开计算器。

进入：

```
Preview Mode
```

状态：

- 当前作品高亮；
- 背景根据作品 Preview Asset 模糊；
- 显示大尺寸作品预览；
- 右侧显示详细信息。

信息：

```
名称

类型

创建时间

更新时间

对象数量

描述
```

类似：

macOS Finder Preview。

### Preview Mode Exit

Preview Mode 退出方式：

- 点击背景空白区域；
- 返回 Normal Gallery。

退出动画：

Preview 内容缩小回原位置；
背景模糊解除；
Gallery 恢复交互。

设计原则：

Preview Mode 是临时浏览状态，不改变项目状态，不进入编辑。

状态闭环：

```
Normal Gallery

↓

Single Click

↓

Preview Mode

↓

Click Blank Area

↓

Normal Gallery
```

---

# 双击

作用：

打开作品。

动画：

```
Preview

↓

放大

↓

进入对应计算器
```

保持空间连续。

避免：

突然页面跳转。

---

# 长按

作用：

进入：

```
Management Mode
```

不是直接 Selection Mode。

该模式用于：

- 多选；
- 删除；
- 移动；
- 加入文件夹；
- 批量分享。

类似 iPad 文件 App。

## Management Mode Interaction

进入 Management Mode 后：

视觉变化：

- 顶部显示管理工具栏；
- 项目显示选择状态标记；
- 页面进入批量操作模式。

交互变化：

Normal Gallery:

```
单击 → Preview
```

Management Mode:

```
单击 → 选择项目
再次单击 → 取消选择
```

支持：

- 多选；
- 删除；
- 移动；
- 加入文件夹；
- 批量分享。

退出：

- 点击完成按钮；
- 点击空白区域；
- 返回 Normal Gallery。

## 状态转换图

```
Normal Gallery

↓

Single Click

↓

Preview Mode

↓

Double Click

↓

Open Project
```

```
Normal Gallery

↓

Long Press

↓

Management Mode
```

## 设计原则

默认交互应该优先支持最高频行为。

浏览场景：

```
Preview > Open > Manage
```

因此：

单击用于预览，

管理功能通过长按进入。

---

# 10. Search

搜索不仅支持文件名。

支持：

```
项目名称

类型

标签

数学对象

公式内容
```

例如：

搜索：

```
sin
```

可以找到：

```
y=sin(x)

Fourier Wave

三角函数实验
```

---

# 11. Project Edit View

布局：

```
┌──────────────┬──────────────┐
│              │              │
│              │ 名称         │
│ Preview      │              │
│              │ 类型         │
│              │              │
│              │ 描述         │
│              │              │
│              │ 更换封面     │
│              │ 删除项目     │
│              │              │
└──────────────┴──────────────┘
```

左侧：

作品封面。

右侧：

编辑信息。

---

# 12. Create Project Entry

创建作品按钮进入：

`Module Carousel`

而不是卡片选择。

---

# 13. Module Carousel

目标：

选择创作模块。

视觉参考：

- iPod Cover Flow；
- GarageBand 乐器选择；
- Apple TV Carousel。

---

布局：

中心：

```
        Icon


    模块名称

    简介
```

左右：

其他模块。

---

## Icon Scaling

中心：

```
scale 1.0
blur 0
opacity 1
```

附近：

```
scale 0.7
blur 2
opacity 0.7
```

远处：

```
scale 0.4
blur 6
opacity 0.3
```

---

## Interaction

左右滑动：

- 无限循环；
- icon 根据距离变化；
- spring 动画吸附。

禁止：

```
1/7
```

这种分页提示。
