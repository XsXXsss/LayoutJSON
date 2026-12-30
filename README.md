# LayoutJSON

**Hierarchical layout exchange for Cadence Virtuoso, written in SKILL.** Load one file in the CIW to import or export JSON. No external interpreter or server is required. Generate the technology catalog from your own authorized installation.

LayoutJSON 是一个跨工艺的版图数据交换工具。它把一个顶层及其可达的普通子单元写入同一份 JSON，供工程师和程序检查、比较、编辑，再在 Virtuoso 中重建。适合 AI 辅助版图和回归测试，不负责自动设计电路、工艺迁移或签核。

## 先跑一个往返

1. 将 [wxJson.il](wxJson.il) 放入可写目录。在已加载目标工艺的 Virtuoso CIW 执行：

   ```skill
   load("/path/to/LayoutJSON/wxJson.il")
   ```

2. 打开已保存的版图，在 CIW 运行 `wxJsonGenerate()`，直接返回两个路径：版图 JSON、工艺 JSON。首次生成会创建所需的子目录；再次生成会核对已有工艺文件，版图文件重名时自动追加 `_2`、`_3` 等序号。不会修改 OA。
3. 也可选择 **CIW → JSON → Export**。优先读取当前编辑单元，可用 **Use Current Layout** 重新获取，也可手选 Library、Cell、View。器件库与技术库分离时，第一次导出前在 **Extra PDK libraries** 中填写附加的原生器件库名，用空格分隔。不要把普通设计库声明为器件库。
4. **Check** 只预检，不建目录、不写文件。**Apply** 或 **Run** 在缺少工艺文件时自动生成，已存在时只核对本版图用到的定义。手动指定的输出版图文件不能已存在。**Run** 成功后关闭窗口，**Apply** 保留窗口。仅准备工艺时可点 **Create Process File**。
5. 切到 **Import**，先选布局 JSON，再核对下方的目标库、单元、视图。选择文件会自动读入源信息；默认保持单元名，为冲突的视图建议 `layout_json`、`layout_json2` 等新名字。首次测试使用独立 QA 库或新视图，选择 **Create**。回读成功后再检查版图。

运行时只有两个数据文件：每个工艺一份本地工艺目录文件，以及每个待交换的顶层一份布局文件。工艺目录以端子、版本、指纹表示 PCell，不逐项列出完整默认参数。实例只记录偏离默认值的参数。

## 三种导入方式

| 模式 | 适用目标 | 写入与保护 |
|---|---|---|
| Create | 全新层次或新视图 | 先检查全部目标，再按子单元优先的顺序写入；不覆盖已有视图。 |
| Update | 已关闭、可写的已有顶层 | 在独立暂存层次中验证，建立并核对原顶层备份，确认后替换顶层；不改共享子单元。回读失败时尝试恢复。 |
| Edit Current | 当前打开、可写、与文件身份一致的视图 | 预览并确认后，在内存中新加普通图形、via、命名 PDK 实例，或移动/旋转已有同名实例。不自动保存。 |

**Edit Current 不是全量覆盖。** 匿名图形按完整几何及归属逐项、按重复次数匹配。未出现在文件里的原有图形不会删除；把一条线的坐标改掉，结果是增加新线，不是替换旧线。原位编辑不支持删线、改已有实例的参数或端子、改子单元、创建新网络或更改 pin、分组、ROD。需要这些改动时用 Create 生成副本复核。

如果目标库内有丢失后端文件的已打开视图，先抢救数据并处理失效视图。不要强行忽略锁。更新不是数据库事务：异常退出或并发修改后，先核查 CIW 中的目标、备份和暂存单元，不能假定已自动恢复。

## 跨工艺生成

通用入口按设计库实际绑定的技术库、DBU 和层用途读取数据，不从设计库名猜工艺。以下例子各自独立，替换成你的库名和路径。

```skill
wxJsonGenerate()
wxJsonGenerateFor("DesignLib" "Top" "layout" "/work/exchange" nil)
wxJsonGenerateFor("DesignLib" "Top" "layout" "/work/exchange" list("ExtraDeviceLib"))
wxJsonGenerateTech("DesignLib")
wxJsonGenerateTech(nil)
```

- `wxJsonGenerate()` 导出当前编辑的单元；`wxJsonGenerateFor` 无需打开窗口，第 4 项是根目录。根目录下分别是 `output/<库>_<单元>_<视图>.json` 和 `processes/<技术库>.json`。默认根目录是脚本目录。
- `wxJsonGenerateTech` 仅创建工艺文件。传入库名时不需要打开版图；传入 `nil` 时从当前版图识别工艺。需要指定输出目录或额外器件库时使用 `wxJsonCatalog`。
- 如果脚本目录只读，使用自定义可写根目录或在表单中指定两个路径。工艺目录只存 PCell 摘要。若缺少必需器件、版本不匹配或新增附加器件库，改用新的工艺目录，不自动覆盖旧目录。
- 服务器与本地 EDA 可分别从各自安装的相同版本 PDK 生成工艺文件。只传输获准交换的版图文件；导入端仍须有匹配的原生 PDK 和工艺文件。不同工艺共用脚本，不是把一个工艺的版图转换成另一个工艺。

## 无界面调用

以下名称和路径均为占位符。最后一个参数为工艺文件目录，也可直接传工艺 JSON 路径；导入另以最后的布尔参数指定是否更新。

```skill
wxJsonCatalog("DesignLib" nil "/work/processes")
wxJsonExport("DesignLib" "Top" "layout" "/work/top.json" "/work/processes")
wxJsonCheck("/work/top.json" "QaLib" "/work/processes")
wxJsonImport("/work/top.json" "QaLib" "Top" "layout_copy" "/work/processes" nil)
```

- `wxJsonShow("Export")` 和 `wxJsonShow("Import")` 打开表单。
- `wxJsonCatalog` 不覆盖同名工艺文件。PDK 升级时先在新目录生成，再比较。
- `wxJsonCheck` 只做数据、层次和技术预检，不创建 OA 单元。表单的 Check 还会检查目标是否可写入。
- `wxJsonImport` 的最后一项为 `nil` 时新建；`t` 时明确请求更新已有、已关闭的顶层。命令式调用不会再弹确认框。
- 若增删了器件类型、层或 via 定义的引用，先确认 PDK，再用 `wxJsonBind("/work/edited.json" "QaLib" "/work/processes" "/work/bound.json")` 重算该版图使用的工艺指纹。不得用于掩盖工艺不一致。

## 维护与边界

- [数据格式与兼容边界](FORMAT.md)：字段、层次、坐标、原生器件、端子归属与 ROD 的约定。
- [维护和回归](MAINTENANCE.md)：最小测试步骤、变更验收、已知限制与故障处理。
- [wxJsonSelfTest.il](wxJsonSelfTest.il)：CIW 内的纯数据测试，无需打开设计，不修改 OA。
- 不提供商业 PDK、技术库、授权信息、用户版图或厂商文档。工艺文件应在本地生成，仅处理可信项目的数据。
- 已在 Virtuoso IC6.1.8 和 IC26.1 环境做过功能验证，版本、工艺、对象类型和测试范围不同，不能推断所有组合均支持。**instTerm → net 是逻辑归属；并不证明 XL 原理图关联、物理导通、DRC、LVS 或 PEX。**
