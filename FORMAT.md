# LayoutJSON 数据约定

## 版图文件：oa-layout/1

普通设计单元只定义一次。顶层由 `library` 和 `top` 确定，`cells` 是可达单元定义的字典。默认库中的 layout 用单元名，其他视图或跨库引用用 `library/cell/view`。一个普通实例的 `master` 是该字典的键；`pdk:` 开头表示保留原生器件主单元。不能用临时扁平图形替代器件。

以下是**合成的结构示例**，不对应实际工艺，指纹是占位符，不应直接导入。

```json
{
  "format": "oa-layout/1",
  "library": "Demo",
  "top": "Pair",
  "technology": "DemoTech",
  "dbuPerMicron": 1000,
  "technologySha256": "<digest of the used technology definitions>",
  "cells": {
    "Pair": {
      "nets": {"P": "signal", "N": "signal"},
      "instances": {
        "X0": {"master": "Unit", "origin": [0, 0], "terminalNets": {"A": "P"}},
        "X1": {"master": "Unit", "origin": [4000, 0], "orientation": "MY", "terminalNets": {"A": "N"}}
      }
    },
    "Unit": {
      "nets": {"local": "signal"},
      "terminals": {"A": {"net": "local", "direction": "input"}},
      "instances": {
        "MN": {"master": "pdk:nmos", "origin": [0, 0], "parameters": {"nf": 2}, "terminalNets": {"G": "local"}}
      },
      "shapes": [
        {"type": "rect", "layer": "Metal1:pin", "net": "local", "terminal": "A", "pin": "IN", "bbox": [0, 0, 100, 60]},
        {"type": "path", "layer": "Metal1", "net": "local", "width": 60, "points": [[0, 30], [400, 30]], "pathStyle": "truncateExtend"}
      ],
      "vias": [{"viaDef": "V12", "origin": [360, 30], "net": "local"}]
    }
  }
}
```

- 坐标、宽度、端部延伸、阵列节距等显式几何均为整数 DBU。坐标为 `[x,y]`，矩形为 `[xmin,ymin,xmax,ymax]`。1 µm 对应 `dbuPerMicron` 个 DBU。器件和 via 的原生参数使用 PDK 自己的类型和单位，不随几何缩放。
- 默认旋转为 R0。简单阵列采用 `array` 对象，其中有 rows、columns、rowPitch 和 columnPitch。复杂阵列和带独立成员绑定的阵列不在当前支持范围。
- `terminalNets` 使用父单元本地网络。字典中没有某端子表示无该记录；值为 null 表示存在显式未绑定的 instTerm。两个实例引用相同子单元可以映射到不同的父网。多指器件若求值后端子集合有变化，用 `evaluatedTerminals` 记录实际集合。
- 图层默认 purpose 为 drawing，其他用途写成 `layer:purpose`。pin 图形引用 terminal 和 pin 名，多个图形可以属于同一个 pin。
- 支持 rect、polygon、line、arc、ellipse、donut、label、path、pathSeg。变长端帽使用 `extensions`。保留标准及自定义 via、普通图形组、部分动态文本、独立 marker、基础边界和阻挡。
- `rods` 的键是原生 ROD 名。master 保存原生路径、矩形或多边形，subparts 保存 enclosurePath、offsetPath、rectangle。choppable 与 chopHoles 表示可切割属性和主路径连续时子部件切口。共享属性使用 sharedProperties，不重复写全部生成图形。
- 不支持的特殊关系、对象链接、约束、分组、属性或显示可能导致拒绝导出。此格式不是整个 OA 库的无损归档。

## 工艺文件：oa-tech/2

所有工艺使用相同字段。每个技术环境单独生成一个文件，文件名通常是技术库名加 .json。相同技术库名的不同版本或叠层需分目录存放。

| 字段 | 含义 |
|---|---|
| technology / dbuPerMicron / grid | 技术库、数据库精度、制造网格 |
| deviceLibraries | 应保留为原生叶节点的库，不包括普通设计子库 |
| layers | 版图层和 purpose 的名称与编号映射 |
| vias | 层关系、stdViaDef 或 customViaDef、原生定义及主单元 |
| devices | 每个器件的默认端子、版本与 nativeSha256 |
| unavailable | 无法读取的器件及原因；不代表其他器件均已验证 |

默认参数和原生类型在运行时从当前 PDK 读取。文件只存其摘要，避免每个器件显式列出全量默认参数；实例 parameters 只写差值。脚本也能读取旧的 oa-tech/1 详细文件。technologySha256 绑定当前布局实际使用的技术定义，而不是整个工艺文件。兼容性判断仍需 live PDK；摘要不是签名或授权凭据。

**不变量**：不得隐式改坐标尺度、强制替换 PCell、展平层次、丢失父子调用、将缺失端子当作接通、跳过工艺差异或把有错误标记的主单元视为有效器件。
