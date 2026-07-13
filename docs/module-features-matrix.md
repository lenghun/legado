# 模块特性清单与业界对比

> 每个模块列出一级特性和二级特性，标注当前方案和业界最佳实践。
> **规则：修改BUG或增加特性前，必须先查本表确认业界方案，不能凭猜测实现。**

---

## M00 MainPage — Tab 导航

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| Tab 切换 | ArkTS Tabs(barPosition:End) | 业界标准 BottomNavigation | 无差距 | — |
| 子组件数据加载 | aboutToAppear 直接加载 | 同上 | 已修复 | — |
| 全屏布局 | setWindowLayoutFullScreen + expandSafeArea | 业界标准沉浸式 | 无差距 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 状态栏动态高度 | getWindowAvoidArea | 业界标准 | 无差距 | — |
| WebView bridge 初始化 | onControllerAttached 回调 | 同上 | 无差距 | — |
| 生命周期清理 | aboutToDisappear flush+shutdown+deactivate | 业界标准 | 已修复 | — |

---

## M01 书源管理

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 书源格式解析 | Legado JSON + Tauri JS 双格式 | Legado 支持更多格式 | 待调研 | 调研 Legado 完整格式 |
| 书源导入 | 网络 URL + 二维码扫描 | 文件导入 + 剪贴板 + 二维码 | 缺文件/剪贴板导入 | 低优先级 |
| 书源检测 | 并行 checkAllSources + 3s 超时 | Legado 批量检测 | 无差距 | — |
| 书源启用/禁用 | Toggle 开关 | 同上 | 无差距 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 书源去重 | URL 去重 | Legado: URL+名称双去重 | 可能漏同名不同URL | 考虑名称去重 |
| 合集导入 | JSON 数组解析 | Legado: 支持嵌套合集 | 待调研 | — |
| 检测结果展示 | AlertDialog 弹窗 | Legado: 列表内联标记 | 弹窗体验差 | 低优先级 |
| 批量编辑 | Checkbox + 全选 + 批量删除 | 同上 | 无差距 | — |

---

## M02 书架管理

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 书籍增删 | addBook/removeBook | 同上 | 无差距 | — |
| 多源合并 | 同书不同源合并 sourceUrls[] | Legado: 同上 | 无差距 | — |
| 阅读位置记忆 | lastChapterIndex + lastPageIndex | 微信读书: 精确到段+字 | 粒度粗 | 可接受 |
| 书架显示 | 书名+作者+进度+源数 | 微信读书: 封面+进度条 | 缺封面 | 低优先级 |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 位置保存时机 | aboutToDisappear 同步保存 | 同上 | 无差距 | — |
| 换源后位置保持 | Math.min(savedIdx, newListLen-1) | Legado: 尽量保持 | 无差距 | — |
| 删除书源级联 | removeSourceFromBooks | 同上 | 无差距 | — |
| 长按删除 | AlertDialog 确认 | 同上 | 无差距 | — |

---

## M03 阅读界面

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 分页排版 | 运行时计算 charsPerLine×linesPerPage | **业界: 预渲染测量** | 纯计算可能不准 | 待调研预渲染方案 |
| 翻页 | SwipeGesture 水平滑动 | 微信读书: 仿真/平移/覆盖 | 只有平移 | 可接受 |
| 章节标题 | 合并到正文首行 | 微信读书: 独立标题行 | 样式不区分 | 低优先级 |
| 全屏沉浸 | setWindowLayoutFullScreen | 业界标准 | 无差距 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 段落缩进 | \u3000\u3000 全角空格 | CSS text-indent | 无差距 | — |
| 每页行数一致 | 动态计算 linesPerPage | 预渲染测量 | 计算可能偏差 | 待调研 |
| 最后一页左上 | justifyContent(FlexAlign.Start) | 同上 | 无差距 | — |
| 页码位置 | 内容流底部 margin 16vp | 微信读书: 固定底部 | 无差距 | — |
| 顶栏/底栏 | 点击切换显示/隐藏 | 微信读书: 同上 | 无差距 | — |
| 加载/错误状态 | 顶栏返回按钮 | 同上 | 已修复 | — |
| 侧滑返回 | onBackPress 拦截 | 同上 | 已修复 | — |

---

## M04 TTS 朗读

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 文字高亮同步 | onStart 通知 + onComplete(第二次)推进 | **业界: 使用媒体播放进度回调** | TTS引擎回调时序复杂 | 待调研媒体进度方案 |
| 速度切换 | [1.0, 1.5, 2.0] + clamp [0.5, 2.0] | 微信读书: 0.5-4.0 连续 | 离散步级 | 可接受 |
| 自动翻页 | 读完一页→handlePageComplete→翻页 | 有声书: 滚动跟随 | 无差距 | — |
| 自动连读 | 读完一章→下一章 | 同上 | 无差距 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 暂停/恢复 | pause()+resume() | 同上 | 已修复 | — |
| 速度切换不闪 | onComplete 第二次推进 | — | 已修复 | — |
| 引擎恢复延迟 | lastStopTime + 200ms | — | 已修复 | — |
| 睡眠定时 | 30→60→90→120→本节后→关 | 喜马拉雅: 自定义时长 | 缺自定义 | 低优先级 |
| 后台播放 | AVSession + backgroundTaskManager | 业界标准 | 无差距 | — |
| 锁屏控制 | AVSession play/pause/next/previous | 同上 | 无差距 | — |

---

## M05 章节列表

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 章节加载 | 远程: Engine → 缓存; 本地: LocalBookManager | 同上 | 无差距 | — |
| 继续阅读 | 按钮跳转到上次位置 | 微信读书: 高亮当前章 | 缺高亮 | 低优先级 |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 缓存命中 | ContentCache.getChapterList | 同上 | 无差距 | — |
| 加载失败 | 错误信息+重试 | 同上 | 无差距 | — |
| 章节序号 | "X." 显示 | 微信读书: 不显示序号 | 无差距 | — |

---

## M06 换源面板

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 换源搜索 | 并行 autoSearchUnassociated | Legado: 同上 | 无差距 | — |
| 源状态显示 | 搜索中/已找到/未找到/已关联 | 同上 | 无差距 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 切换速度 | 已关联: 立即; 新找到: 800ms 延迟 | Legado: 立即 | 800ms 多余 | 可移除 |
| 当前源置灰 | opacity 0.5 + 不可点击 | 同上 | 无差距 | — |

---

## M07 设置

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 缓存管理 | 查看数量 + 清除 | 同上 | 无差距 | — |
| 版本信息 | 显示版本+Bundle | 同上 | 无差距 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 帮助弹窗 | ⓘ 图标弹窗说明 | 同上 | 无差距 | — |
| 清除确认 | AlertDialog 确认 | 同上 | 无差距 | — |

---

## M08 本地书管理

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| TXT 导入 | FilePicker + 章节正则解析 | **业界: 更完善的章节识别** | 正则简单 | 待调研 |
| 章节解析 | /^第[一二三四五六七八九十百千零\d]+[章节回卷]\s*.+/gm | **业界: 多种标题格式** | 缺"序章"/"楔子"/"Chapter" | 待调研 |
| 文件存储 | JSON 整文件存储 | **业界: 分章文件 or DB** | 大文件慢(已加内存缓存) | 可接受 |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 内存缓存 | Map<bookKey, LocalBookData> | 同上 | 已修复 | — |
| 编码检测 | 假设 UTF-8 | **业界: 自动检测 GBK/UTF-8** | 缺 GBK 支持 | 待调研 |
| 无标题分段 | 3000 字一段 | **业界: 按段落+字数** | 粗糙 | 可接受 |

---

## M09 书架搜索

### 一级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 多源并行搜索 | Promise.all + 10s 超时 | Legado: 同上 | 无差距 | — |
| 结果去重 | makeBookKey(name+author) | 同上 | 无差距 | — |
| 本地+远程分离 | 本地优先 + 分隔线 | 微信读书: 同上 | 已修复 | — |

### 二级特性
| 特性 | 当前方案 | 业界方案 | 差距 | 改进 |
|------|---------|---------|------|------|
| 源命中数显示 | sourceCount + "N源"标签 | Legado: 同上 | 已修复 | — |
| 排序 | 本地优先 → 源数降序 | 同上 | 已修复 | — |

---

## 待调研清单

以下特性已调研完毕，结果见调研报告：

1. **分页排版** — ✅ 已调研：业界全部用预渲染测量，ArkTS 有 `measureTextSize` + 二分查找 API，不需要估算
2. **TTS 高亮同步** — ✅ 已调研：read-aloud 双引擎契约 + audiobook.koplugin 估算回退；当前段落级够用，句子级是改进方向
3. **TXT 章节解析** — ✅ 已调研：Readest 两层正则(标准+fallback)，章卷同 alternation，卷量词必须跟分隔符
4. **编码检测** — ⏳ 待调研
5. **书源格式** — ✅ 已调研：Legado BookSource 含 bookSourceType/header/jsLib，当前够用

## 调研结果摘要

### 分页排版（最高优先改进）
- **业界共识**：全部预渲染测量，没有一家用数学估算
- **ArkTS API**：`getUIContext().getMeasureUtils().measureTextSize({ textContent, constraintWidth, ... })` 返回多行文本实际高度
- **推荐方案**：`measureTextSize` + 二分查找定页边界，替换硬编码估算
- **参考**：Legado TextChapterLayout、epub.ts Canvas measureText、CoolReader lvpagesplitter

### TTS 高亮同步
- **业界方案**：read-aloud 双引擎统一契约 `(sentenceId, wordIndex)`，audiobook.koplugin 句子级队列 + 估算回退
- **当前方案**：段落级高亮 + onComplete 第二次(播放完成)推进
- **改进方向**：句子级分 chunk（按 。！？ 分句）+ 字符比例估算句内高亮位置
- **参考**：https://github.com/gastonche/read-aloud、https://github.com/stradichenko/audiobook.koplugin

### TXT 章节解析
- **业界方案**：Readest 两层正则（标准章节 + fallback 分段）
- **关键**：章和卷在同一 alternation；卷量词必须跟分隔符（防"第一封信"误匹配）；支持楔子/序章/Chapter
- **改进**：当前正则 `/^第[一二三四五六七八九十百千零\d]+[章节回卷]\s*.+/gm` 缺少序章/楔子/Chapter X 格式
- **参考**：https://github.com/readest/readest/blob/30727d35/apps/readest-app/src/utils/txt.ts

### 搜索（高优先改进）
- **Legado 方案**：流式合并(mapParallelSafe) + 四级排序(equal > tags > contains > other) + 进度反馈
- **当前差距**：Promise.all 等全部完成 + 无排序 + 无进度
- **参考**：https://github.com/LegadoTeam/legado/blob/master/app/src/main/java/io/legado/app/model/webBook/SearchModel.kt

### 后台播放（需确认）
- **HarmonyOS 最佳实践**：STREAM_USAGE_AUDIOBOOK + 暂停时取消长时任务 + audioInterrupt 监听
- **需检查**：当前是否用了 AUDIOBOOK 流类型、暂停时是否取消长时任务
- **参考**：https://gitcode.com/openharmony/docs/blob/OpenHarmony-6.0-Release/en/application-dev/media/avsession/avsession-background-scene.md

### 睡眠定时（高优先改进）
- **Audiobookshelf 方案**：章末定时 + 淡出(最低10%) + 摇晃重置
- **当前差距**：只有固定时长定时，缺章末模式
- **改进**：在 onChapterComplete 回调中判断"章末模式"则停止
- **参考**：https://github.com/advplyr/audiobookshelf/issues/2059
