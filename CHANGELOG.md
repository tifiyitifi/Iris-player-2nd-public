## v2.1.4

### Changelog

1. Settings: Play and General now open on a group index; tapping a group opens its settings, Back or Escape returns to the index, and search covers both tabs. Screenshot folder settings have their own Screenshots group
2. Gesture regions: each double-tap region can ignore single taps for a set time after a confirmed double tap (default 10 seconds, shown with time units); seek regions are on by default and old layouts migrate once, only the double-tapped region is affected, and the guide shows the note. The side profiles' vertical-pan strip fills its old dead zone with the nearest function
3. Tags: the library gets a pinned Tags entry with a two-level browser (pinned tags first, newest tag-add first, direction and ordinary media sorts; tapping a file plays the whole tag from it). A scenario can add a whole tag as a source, and deleting a tag clears its source rows; tag source rows explain themselves instead of opening an empty folder
4. Player display: picture adjustment adds a scope selector (This video / All videos, default All videos; carried within the run only, Reset all keeps the scope, switching back to This video takes effect at the next media change), the desktop Alt+V shortcut (configurable in Settings -> Keyboard) and a help section. The brief progress hover now hides the media name by default, with untouched old defaults migrated once
5. Sub Audio source set: Sub Audio now has its own scenario source set, choosing Tag only, Tag + foreground (default), Foreground only or Custom, with automatic or manual refresh and Sync now; loading a scenario replaces the set and switches to Custom after confirmation. Its queue, sources, browse, preview and search share the scenario surfaces and act on the Sub Audio instance; a visible playing row no longer recenters on a switch
6. Sub Audio picture: the layout now includes picture-in-picture (9 anchors, 15-50% size, default 30% bottom-right) and split (side by side or stacked, foreground share 30-80%, default 70/30) besides fullscreen; an empty pane collapses to one picture, and one layout-aware action shows or hides the Sub Audio picture
7. Sub Audio playback: starting Sub Audio keeps the controls on the foreground video by default (a saved opt-in is kept). When Sub Audio is parked (outside its effective range), the slider shows what it would play at the foreground moment, previews while dragging, commits once on release and draws saved mapping bands, while projected dial/slider drags leave the video untouched. Repeat-one loops from the file's own head, a scrub no longer triggers stall resync, and releasing resources frees the resident engine
8. Desktop and Windows: Alt+Left/Right steps by the configured seek step (default 5 seconds) with an exact landing, and Space/Enter no longer press focused player or title-bar buttons; the Windows exit-path crash is fixed
9. Tests and privacy: new feature checkers cover gesture regions, the settings page, tag sources and the title overlay; subtitle test fixtures use neutral placeholders, the local privacy gate warns on private LAN addresses in tests, and retired Sub Audio source-rule strings are removed

### 更新日志

1. 设置：播放与通用改为组索引页——点开分组查看该组设置，返回或 Esc 回到索引，搜索同时覆盖两个标签页；截图目录设置独立成「截图」分组
2. 手势区域：每个双击区域都可设置「双击后忽略单击」的时长（默认 10 秒，按时/分/秒显示）；跳转区域默认开启，旧布局只迁移一次，且只影响被双击的区域，手势指引会显示提示。侧边配置的竖向滑动条补齐原来的死区，改为最近的功能
3. 标签：媒体库新增固定的「标签」入口和两级浏览（置顶标签在前、默认按加入时间倒序，可切换方向与普通媒体排序；点文件会从该文件开始播放整个标签）。场景可把整个标签添加为来源，删除标签会清掉对应来源；标签来源行会说明自身，不再打开空文件夹
4. 播放器显示：画面调整新增「生效范围」——仅当次 / 一直（默认「一直」，仅本次运行内跨视频保留，「全部重置」保留范围，切回「仅当次」从下一个视频起恢复），桌面可用 Alt+V 打开面板（可在 设置 → 键盘 修改），并补充帮助说明。极简进度悬停默认隐藏媒体名称，未改过的旧默认只迁移一次
5. 副音来源集合：副音现在有自己的场景来源集合，可选 仅标签 / 标签 + 前台（默认）/ 仅前台 / 自选，支持自动刷新、手动刷新和同步刷新；加载场景会先确认，替换来源后切换为自选。副音的队列、来源、浏览、预览和搜索共用场景界面并按副音实例操作；当前播放行可见时切换不再重新居中
6. 副音画面：布局新增画中画（九个位置、15-50% 大小，默认 30% 右下）和分屏（左右或上下，前台占比 30-80%，默认 70/30），与全屏并列；没有画面的窗格会退回单画面，显示/隐藏副音画面的操作按布局在各入口统一
7. 副音播放：启动副音默认不再抢走控制栏（已保存的开启选择保留）；超出副音生效范围时，进度条显示副音在前台当前时刻会播放的位置，拖动实时预览、松开一次提交并显示已保存的映射区段，拖动投影圆盘/滑条不会影响视频。单曲循环从文件自身开头循环，拖动时不再触发卡顿重同步，彻底关闭副音会释放常驻引擎
8. 桌面与 Windows：Alt+左/右按设置的跳转步长（默认 5 秒）精确落点，Space/Enter 不再触发获得焦点的播放器或标题栏按钮；修复 Windows 退出路径崩溃
9. 测试与隐私：新增手势区域、设置页、标签源和标题覆盖的功能检查；字幕测试夹具改用中性占位名，本地隐私门禁对测试中的私有局域网地址给出警告，并移除已退役的副音来源规则文案

## v2.1.3

### Changelog

1. Gravity orientation: a new app-wide switch (default ON) follows the gravity sensor so the picture stays upright even with system rotation locked; it changes window orientation, not the picture, and lives in Settings -> Play and the player's picture adjustment panel
2. Speed: the phone's transient (top) and regular (bottom) rates are now independent, so a transient hold no longer overwrites the regular restore memory; the dual-axis wheel becomes two stacked bars, and an off-grid preset rate hides the selector until the first real step
3. Queue order on override: playing a new folder, selection or dropped batch no longer rewrites the queue's chosen sort or shuffle (default ON); "Original" still learns the newest source-view sort, and the switch is per scenario
4. Head and tail appends: the desktop append strip is split 35/30/35 for head, merge and tail; each append action becomes one block with the base sort kept inside it, a Virtual Media merged row sorts by its totals only within its block, a middle drop unpins a row, and a drop that changes nothing says so
5. Custom queue: a custom order is stored as append blocks and paging no longer walks the whole stream; the data is published atomically, and a drop in an append band jumps once to the page the batch landed on while other refreshes keep the viewport
6. UNC shares: rows on a UNC share open with the share head restored, so playback no longer fails with an "Invalid argument" error
7. Seek and Sub Audio steps: exact Alt+Left/Right steps keep accumulating across a rewind, a direction reversal re-anchors, the Sub Audio step OSD target survives the burst timeout, and tail exact targets persist on both backends; Alt+arrow exact stepping is registered for the desktop keyboard
8. Player: dual-axis speed sessions drive only their assigned axis and keep an off-grid anchor until the first real step; one append batch id is stamped per head/tail drop and survives settings transfer; v54 -> v55 migration is covered by a real-database test
9. Tooling: an ABI-matched build-and-install script, a dev disk-space cleanup helper, and a parameterized release publisher that dry-runs without fetching and only fast-forwards the public branch
10. Privacy and tests: real media titles in fixtures are replaced with neutral stand-ins, and the local privacy gate now rejects flagged file-name patterns in every file, tests included

### 更新日志

1. 重力方向：新增全局开关（默认开启），跟随重力传感器让画面保持直立，即使系统锁定旋转也能用；它改变窗口方向而不是画面，入口在“设置 → 播放”和播放器“画面调整”面板
2. 倍速：手机端的瞬时（顶部）与常规（底部）倍速互相独立，瞬时按住不再覆盖常规倍速的恢复记忆；双轴转轮改为两条上下排列的调节条，预设速率不在网格上时隐藏选择器直到第一次真实步进
3. 覆盖时的队列顺序：播放新文件夹、选区或拖入批次不再改写队列已选好的排序或乱序（默认开启）；“原始”仍会学习最新的来源视图排序，开关按场景生效
4. 头部与尾部追加：桌面追加条按 35/30/35 分为队首、合并、队尾；每次追加成为一个块，块内保持基础排序；Virtual Media 合并行只在所属块内按总量排序；中间区拖放解除固定；没有改变内容的拖放会明确说明
5. 自定义队列：自定义顺序按追加块存储，翻页不再遍历整个流；数据一次性原子发布；追加区拖放只跳一次到批次落地的页面，其他刷新保持当前视口
6. UNC 共享：UNC 共享行用恢复后的共享头打开，播放不再报“Invalid argument”
7. 跳转与副音步进：精确 Alt+左/右 步进在倒回后继续累加，方向反转会重新锚定；副音步进的 OSD 目标能越过 burst 超时；两个后端的尾部精确目标都会持久化；桌面键盘新增 Alt+方向键精确步进
8. 播放器：双轴倍速会话只驱动被分配的轴，并在第一次真实步进前保持离网格锚点；每次头/尾拖放标记一个追加批次 id 并在设置迁移中保留；v54 → v55 迁移有真实数据库测试
9. 工具：新增按 ABI 匹配的构建安装脚本、开发磁盘清理助手，以及参数化发布脚本（预演不 fetch，只快进公开分支）
10. 隐私与测试：测试夹具中的真实媒体标题替换为中性占位名；本地隐私门禁现在会在所有文件（包括测试）中拒绝标记的文件名类型

## v2.1.2

### Changelog

1. Virtual Cut now joins Virtual Merge: a plan with one kept range or several — including reordered or repeated ranges — merges with the plan's total kept length as its segment duration, and a repeated source point resumes from its first hit; the active plan is recognised even when its path differs only by separators or letter case, and a backend without EDL support still merges the untouched source
2. A cut-plan change reaches playback and every list at once: editing a plan re-derives the merge already playing without reopening it, activating or closing a cut re-groups the open queues, a media rescan refreshes the cut project index before announcing the change, and none of these re-arm folder probing or bring back dismissed scan prompts
3. While the Virtual Merge master switch is paused, choosing to use or not use a folder asks first — resume only this folder, resume everything, or cancel (the folder-only choice is greyed out with a reason when no other rule is enabled) — and writes no rule until you choose; the player switch then shows the resumed state and clears the paused banner in the same update, and a failed switch write leaves the switch where it was and says so
4. Folder actions are all-or-nothing: if "keep only this folder" cannot close another rule, or the folder-rule or switch write then fails, every rule it already changed is restored and the failure is reported once — one folder action no longer re-resolves the tag view or re-fetches every open queue twice
5. Creating, editing, enabling, pausing or importing a Virtual Merge rule re-groups every open queue in place, including the always-mounted desktop queue dock, without restarting the playing file; a queue set to follow the playing item moves to the merged row it now lives in
6. A new Picture adjustment panel in the player's More menu: horizontal and vertical mirror, four clockwise quarter turns, and brightness, contrast and saturation sliders — session-only, reset when the video changes or the app restarts, re-applied after every open on both backends, with a reset button per control that is enabled only while that control is off its default; screenshots now freeze the picture at the moment the shot is requested, so a later rotation or mirror is never baked into the saved file, and a failed post-process still saves the original frame
7. The fullscreen queue panel is now a transient overlay: it opens over the picture and closes on Esc, its header X, the queue key or a picture click; concealing it releases keyboard focus, a brief pointer crossing no longer makes it flicker, re-opening cancels a pending auto-hide, and it neither fights the control bar nor swallows the bar's own summon strip

### 更新日志

1. 「虚拟剪播」现在可以加入「虚拟合播」：方案保留 1 段或多段（含顺序被打乱或重复的片段）都会合并，片段时长取方案全部保留区间的总长，重复的源时间点从第一次命中处续播；激活的方案与扫描到的工程仅分隔符或大小写不同也能识别；后端不支持 EDL 时按未剪的原片合并
2. 剪播方案的变化会立即传到播放和所有列表：编辑方案会就地重算正在播放的合并、不重新打开视频；打开或关闭剪播会重排已打开的队列；媒体重扫会先刷新剪播工程索引再广播变更；这些操作都不会重新触发文件夹探测，已关闭的扫描提示也不会再次出现
3. 虚拟合播总开关处于暂停时，对文件夹选择「使用 / 不使用」会先询问——仅恢复此文件夹、恢复全部、取消（没有其他规则时「仅恢复此文件夹」会置灰并说明原因）——在你选择前不写入任何规则；恢复后播放器的总开关立即显示为开启并同时清除暂停提示条；总开关写入失败时保持原状态并明确提示
4. 文件夹操作是全有或全无的：「只保留此文件夹」若无法关闭其他规则，或随后文件夹规则、总开关写入失败，已经改动的规则会全部还原，且只提示一次；一次文件夹操作不再重复解析标签视图、重复刷新每个已打开的队列
5. 新建、编辑、启用、暂停或导入虚拟合播规则后，所有已打开的队列（含常驻的桌面队列停靠栏）会就地重新分组，正在播放的文件不会重启；设为「跟随正在播放」的队列会移动到合并后所在的那一行
6. 播放器「更多」菜单新增「画面调整」面板：水平 / 垂直镜像、四档顺时针旋转，以及亮度、对比度、饱和度滑块——仅当前会话有效，切换视频或重启应用后复位，两种后端在每次打开后都会重新应用；每个控件有独立复位按钮，只在该控件偏离默认值时可用；截图按「按下截图那一刻」的画面处理，之后再做旋转或镜像不会写进已保存的文件，后处理失败时仍保存原始帧
7. 全屏队列面板改为临时浮层：显示在画面上方，按 Esc、面板标题栏的 ×、队列快捷键或点击画面即可关闭；隐藏时释放键盘焦点，指针短暂越界不再让它闪烁，重新打开会取消待执行的自动隐藏，也不会与控制栏及其唤出边缘互相抢占

## v2.1.1

### Changelog

1. Virtual Media is now Virtual Merge (虚拟合播) and the LosslessCut cut feature is Virtual Cut (虚拟剪播, "虚剪" on tight tabs); menus, dialogs, settings and the transfer section use the new names, and saved rules/settings keep working unchanged
2. A new per-folder switch in the player's More menu: use or do not use Virtual Merge for the currently playing video's own folder only. It takes effect on the video already playing — position and audio continue, no reopen — and can carve one folder out of a recursive merge; at most one enabled folder rule may exist per path, and a conflict asks which one stays
3. Tag commands: a lone 0 now means every tag — `+0` adds the current file to all tags, `-0` removes it from all; in a mixed line like `+0.2` the 0 is ignored, and `*0` keeps its "no tag" meaning
4. 副音: transport presses from every surface (keyboard, gestures, ring dial, control bars) no longer rewrite the foreground's play preference while 副音 owns the controls; a stop or play issued during a slow WebDAV/FTP open now lands; a finished 副音 no longer pauses the foreground; the duck volume follows an exhausted / queue-ended / out-of-scope / 剪播 run; prev/next follows the foreground's direction, 立即更新 keeps the playing track, and a queue-row tap is audible immediately
5. Virtual Merge fixes: a failed first feed recovers instead of freezing; one broken file advances exactly one segment; SAF single picks read duration and progress correctly; the same Windows/SMB folder spelled with different case reuses one rule; switching a folder off no longer leaves a stale resume anchor
6. A/P/B editor: the timeline measures the file it names (an empty 副音 row is inert), and a resolved duration now reaches the timeline so cross-file rolls and lengths update without reopening
7. Stability: reusing one player for the Virtual Merge duration scan stops the media_kit "callback invoked after it has been deleted" abort during playback; the live seek step is saved on close; startup errors are logged instead of closing the app; Android pauses playback when backgrounded

### 更新日志

1. 「虚拟媒体」更名为「虚拟合播」，「简播」更名为「虚拟剪播」（紧凑标签页显示「虚剪」）；菜单、对话框、设置页与设置迁移分节都使用新名称，已保存的规则和设置不受影响
2. 播放器「更多」菜单新增按文件夹开关：只对当前视频的直接文件夹选择「使用 / 不使用」虚拟合播。对正在播放的视频立即生效——位置和声音连续、不重新打开；也能把某个文件夹从递归合并中单独剔出；同一路径最多只能有一个启用的非递归文件夹规则，冲突时会询问保留哪一个
3. 标签命令：单独的 `0` 现在表示全部标签——`+0` 把当前文件加入所有标签，`-0` 把它从所有标签移除；在 `+0.2` 这类混合写法中 0 会被忽略，`*0` 仍表示「无标签」
4. 副音：在副音掌控控制时，来自键盘、手势、环形表盘和控制栏的播放/暂停不再改写前台的播放偏好；慢速 WebDAV/FTP 打开过程中发出的停止或播放不再被丢弃；副音播完不再把前台带成暂停；静音避让音量跟随「已耗尽 / 队列结束 / 超出作用范围 / 剪播」状态；上一集/下一集跟随前台方向，「立即更新」保留正在播放的曲目，点击队列行立即出声
5. 虚拟合播修复：首个 feed 失败会恢复而不是卡在切换中；一个损坏文件只前进一段；SAF 单选文件按时长与进度正确读取；Windows/SMB 上同一文件夹仅大小写不同会复用同一规则；关闭某文件夹不再留下过期的续播锚点
6. A/P/B 编辑器：时间轴按它实际指向的文件测量（空副音行不可拖动），解析出的时长会实时进入时间轴，跨文件进位与长度无需重开即可更新
7. 稳定性：虚拟合播时长扫描复用一个播放器，避免播放中 media_kit 的「callback invoked after it has been deleted」中止；关闭应用时会保存实时步进值；启动异常只记录日志而不再关闭应用；Android 退到后台时暂停播放

## v2.1.0

### Changelog

1. Multi-window: open the previous or next episode in a new window via Shift+PageUp/Down, or from the window and queue menus, and it plays the item the current window would have played. Holding that shortcut no longer opens one window per key repeat
2. Scanning is faster and starts showing results instead of waiting: a folder becomes browsable and playable within seconds while durations and resolutions fill in behind it, a slow file can no longer hold up playback, an interrupted multi-folder scan continues where it stopped, and a folder dropped onto the window is scanned without an extra question. Desktop and phone now quote the same scan-speed reference, and the pre-scan estimate also accounts for how much the folder count itself costs. On Android, a SAF subfolder opens the folder you picked instead of falling back to the storage root, progress and the scan info show readable paths instead of `content://...`, the percentage and remaining time no longer sit at "estimating", and local storage that had become unreadable on Android 10 is readable again
3. File names now sort the way people read them — `1, 2, 10` instead of `1, 10, 2` — in the file browser, media library, play queue, tag views and search. Upgrading rebuilds the saved order once, the first time you open one of those lists (a few seconds even for a very large library); every list after that is instant
4. The play queue follows what is playing: a new "Auto-locate on switch" setting (on by default) jumps an open queue to the episode that just started and centres its row, including episodes started from another window. Turn it off and the manual "Go to current" stays. Playing a row on page 2 no longer throws the list back to page 1
5. Files dropped into a scenario and files found through search play again — even when their folder is outside the scenario's scan sources. Only items that are genuinely gone are reported as unavailable
6. 简播: a LosslessCut cut or merge project plays as its own timeline while the source file stays untouched, every project binds to its own video, and 副音 plus the cut tab always follow the cut that is actually playing
7. 副音: after its queue runs out the gate restarts it, it never lands on the foreground file, and when you switch between two cuts it resumes once the new cut is open instead of being audible during the switch
8. Keyboard and lists: Alt+' toggles 副音 for the current video and Alt+; toggles which side the controls act on. Holding a key no longer repeats actions — only the cursor moves — so a held P no longer toggles playback over and over and F2/F3 no longer stack dialogs and Explorer windows. Space/Enter can no longer pop up the page-jump box by accident (Ctrl+G opens it), and holding Delete in the playlist removes one row instead of several
9. Other fixes: right-click menus close on an outside click, the last step at the end of a file no longer freezes the picture, adding a storage no longer duplicates the same drive, the library's "resolution" sort really sorts by resolution, every page of the phone gesture guide opens in the editor again, and virtual media gains a player "More" entry plus a seamless-merge master switch. Fixed: on the phone, reopening a media could resume from 0 in some cases

### 更新日志

1. 多窗口：用 Shift+PageUp/Down，或窗口菜单、队列菜单，在新窗口打开上一集 / 下一集，播放的正是当前窗口接下来会播的那一项；按住快捷键不会每次自动重复都多开一个窗口
2. 扫描更快，也不用等全部扫完：文件夹几秒内就能浏览、能播放，时长和分辨率在后台补齐；一个慢文件拖不住播放；多文件夹扫描被中断后会从断点继续；把文件夹拖到窗口上直接开始扫描，不再多问一句。桌面和手机现在引用同一份扫描速度参考，预估里也说明文件夹数量本身要花时间。Android 上，SAF 的子文件夹会打开你指定的那一层，而不是退回存储根目录；进度和扫描信息显示可读路径，而不是 `content://...`；百分比和剩余时间不再一直停在「估算中」；Android 10 上此前变得不可读的本地存储也恢复可读
3. 文件名按人的读法排序：`1、2、10` 而不是 `1、10、2`，覆盖文件浏览、媒体库、播放队列、标签视图与搜索。升级后第一次打开这些列表时会把保存的顺序重建一次（即使库很大也只要几秒），之后每次都是即时的
4. 播放队列跟随当前播放项：新增「切换视频时自动定位」开关（默认开启）。切到新一集时，已打开的队列会跳到那一行并居中——从其它窗口起播的也算。关掉后仍可手动「定位当前」。在第 2 页播放某一项，列表不会再被弹回第 1 页
5. 拖进场景的文件、以及通过搜索找到的文件又能正常播放了，即使它的文件夹不在场景的扫描来源里；只有真正不存在的文件才会被提示不可用
6. 简播：LosslessCut 的剪切 / 合并项目作为独立时间轴播放，源文件保持原样；每个项目绑定它自己的视频；副音和简播页签始终跟随真正在播的那一刀
7. 副音：队列跑完后能重新拉起；副音队列不会落到前台文件上；在两刀之间切换时，会等新的一刀打开再恢复，而不是在切换过程中先响出来
8. 键盘与列表：Alt+' 切换当前视频的副音，Alt+; 切换控制作用在前台还是副音。按住键不再重复触发动作——只有光标会移动——按住 P 不再反复切换播放状态，按住 F2/F3 也不再叠出一串对话框和资源管理器窗口。空格 / 回车不会再误弹出跳页框（Ctrl+G 才是打开它的方式），在播放列表里按住 Delete 只删一行，而不是连着删掉好几行
9. 其它修复：右键菜单在点击别处时关闭；在文件末尾再按步进不会把画面卡住；添加存储不会重复添加同一磁盘；媒体库的「分辨率」排序真的按分辨率排；手机手势指南的每一页都能重新打开编辑；虚拟媒体在播放器「更多」菜单新增入口，并新增无缝合并总开关。修复手机端部分情况下重开续播从 0 开始的问题

## v2.0.11

### Changelog

1. Player tail-step mpv parity: a forward step that reaches the end stays a normal relative keyframe seek and finishes through the playloop's own EOF collapse (later presses swallowed, 300ms collapse window), instead of an absolute seek per repeat that parked the picture at the tail; step presses arriving while a media switch is in flight are dropped, and a rewind or absolute seek clears the pending tail arm
2. Player attribution fixes: live-progress samples and media-info write-back are bound to the media whose open completed, so the previous file's tail position can no longer be persisted under the next entry and every row no longer inherits its predecessor's duration and dimensions; a corrected duration re-resolves open lists
3. Media library hardening: duplicate-repair merges position and completion from the same playthrough (a half-watched row is no longer marked finished), folds storage base-path case on case-insensitive filesystems, keeps a survivor source on a third storage instead of deleting it by path alone, and counts path depth like the scan; progress writes retry transient SQLITE_BUSY/LOCKED under a fail-fast busy_timeout instead of dropping the sample; the cross-window scan lease is taken after the interrupted-scan prompt; a startup open request for a deleted library falls back to the normal resume
4. Scenario rescan refreshes manually added items: explicit files outside every scan root are re-probed file by file (existence-checked first, offline-safe), an open queue re-resolves through the media generation so corrected durations and order appear without restarting, and the explicit marker is now recessive grey text instead of a badge
5. Windows: the video right-click menu gains an Explorer reveal entry for the currently fed file (gated on a revealable on-disk path)

### 更新日志

1. 播放器尾部步进改为 mpv 对齐：到达结尾的前进步进保持普通相对关键帧 seek，由 playloop 自身的 EOF 折叠完成（后续按压吞掉、300ms 折叠窗口），不再每次重复都发绝对 seek 导致画面卡在片尾；媒体切换途中的步进按压直接丢弃，倒带与绝对跳转会清除挂起的尾部 arm
2. 播放器归因修复：实时进度采样与媒体信息回写只归属 open 已完成的那个媒体，前一个文件的尾部位置不再写到下一个条目下，每行不再继承前一个文件的时长与分辨率；时长被修正时打开的列表会重新解析
3. 媒体库加固：重复存储合并改为同一次播放的位置与完成标记一起走（半看行不再被误标完成），大小写不敏感文件系统上存储根路径按自身规则折叠，第三方存储上的同路径来源不再按 path 误删，path depth 与扫描口径对齐；进度写在 fail-fast busy_timeout 下对瞬时 SQLITE_BUSY/LOCKED 做有界重试而不是丢采样；跨窗口扫描租约改在中断扫描弹窗之后再拿；启动打开请求指向已删除媒体库时回退到常规恢复
4. 场景重扫刷新手动添加项：扫描根覆盖不到的显式文件逐个重探测（先做存在性检查、离线安全），打开的队列通过 media generation 重新解析，修正后的时长与排序无需重启即生效；显式标记改为低调灰色文字，不再是 badge
5. Windows：视频右键菜单新增定位当前播放文件（在 Explorer 中选中该文件，仅在可定位的本地路径下出现）

## v2.0.10

### Changelog

1. Fixed a bug where dropping a folder that was not fully scanned triggered a scan but did not update the play queue; playback now starts as soon as the scan finishes

### 更新日志

1. 修复了拖放未完整文件夹触发扫描却不更新播放列表的 bug，现在扫描完直接开始播放

## v2.0.9

### Changelog

1. Screen lock: a lock entry on the phone control bar, the one-handed side panel, the tablet / wide-desktop bars and the More menu arms a topmost touch guard over the video. While armed every tap, swipe, long press and double tap is swallowed instead of reaching the gesture layer, the control bar or the title; the lock chrome (title plus one unlock button on each edge) fades showControl-style, sits clear of the camera cutout in landscape, and either edge button releases it. Back now releases the lock instead of leaving the player, keyboard shortcuts are gated too, and the guard never survives a player teardown
2. Sub Audio is now a second instance of the scenario mechanism instead of its own rule system: its candidate list is the reserved 「副音备选」 tag's view (the same view the foreground tag play uses), every app-identity entry keeps its own foreground/background pair, so a custom entry's Sub Audio list and position are isolated, and the list position is remembered across restarts. The queue panel is the same paginated scenario browser the foreground uses, backed by a window over the resolved stream, so a very large library plays without materialising it, a row tap plays the row it shows, and repeat/shuffle belong to the background scenario itself
3. Sub Audio alignment decides its anchor from the two REAL durations instead of a stored preference: not shorter than the video means one shared clock, shorter but the video's remaining time fits inside it means the 副音's end lands on the video's end, otherwise the 副音 starts at 00:00 under the current video position. The rule is continuous at both boundaries and degrades to the shared clock on an unknown duration; queue durations are probed for real (unresolved rows are flagged red with an explainer and a retry); activation no longer rewinds the video; and 「下一首」 honours repeat off. The pinned offset survives a cross-file continuation, and the in-app known issues state what a manual re-align and a virtual-media segment switch do to it
4. External subtitles are persisted with the media row (schema v50): every DB-resolved surface (scenario, tag, play queue, library tab, virtual-media feed, search) now offers the file's external tracks and auto-selects one, instead of only a live storage listing doing so. A subtitle address is rebuilt from the CURRENT storage record, so a signed WebDAV query or fragment and an FTP endpoint change are honoured, and a dead track reports its failure in a dialog instead of failing silently. Subtitles are paired with a video by the longest dot-separated name prefix, so `Show.S01E01.zh.ass` no longer attaches to `Show.S02E01.mp4`, and the track panel shows each subtitle's own file name
5. Android SAF single picks get a real database identity (schema v51): a file opened through ACTION_OPEN_DOCUMENT has no tree path, so every pick of one storage collapsed onto a single empty-path row and the second pick overwrote the first. The document uri is now the canonical path, existing rows are re-keyed (a duplicate empty-path row is dropped), probed durations and progress land on the row that was actually probed, and the scenario append / override pickers keep path-less SAF picks instead of filtering them out
6. Step seeking uses mpv's native relative keyframe seek: a tap no longer pays for a full precise seek and rapid taps no longer swallow intermediate targets. The displayed and persisted target is anchored to the engine's reported position so it cannot drift behind the picture during a long burst, the delta is clamped at both media bounds, a tail step can no longer land exactly on the duration (which fired an instant completion), progress is saved at the observed position rather than an unplayed keyframe target, and the fvp backend keyframe-seeks like media_kit. Keyframe quantisation is documented in the known issues
7. Windows portable self-update actually runs: the hand-off used to launch PowerShell detached from a GUI process, which exits without executing a single line, so "check for updates" closed the app and changed nothing. The hand-off now runs through a console, and pre-flights the updater, the package (non-empty ZIP) and the install directory before the app closes, so a refusal keeps the app open and names the failed check. The hand-off is recorded and the next launch reports whether it landed; the updater validates the ZIP before extraction (refusing entries that would escape the temp folder), cleans its own temp tree, and relaunches IRIS on every failure path. Downloads go to a per-attempt temp file and are published atomically, a body deadline and an overrun fuse bound the transfer, and the package is re-verified (size + SHA256) before hand-off, so a swapped file cannot be installed
8. Update verification can no longer fail open: a payload without an advertised size is pinned to the transport's Content-Length, "no checksum index and no advertised size" is refused instead of installing on the PK header alone, an index that names other assets but not this one refuses the download, and an unreadable index still downloads but says in the progress window that the digest is not being checked
9. Settings transfer is transactional and honest: an overwrite import clears and rewrites a scenario inside one transaction, so a mid-way failure changes nothing; a scenario that cannot be encoded is counted on the section row and trips the partial-export confirmation instead of producing a "complete" backup missing scenarios; the export audit entry is written only after the file exists; overwrite targets match by name among SAVED scenarios only, so an import can no longer rewrite the internal Playing / Background workspaces or mint a second internal row; explicit items keep their batch / media / sort keys; and an imported exclude rule no longer overwrites an unrelated scenario's rule
10. Media library: one unreadable entry (a locked file, a child that vanished mid-listing, a denied subtree) no longer aborts the whole directory into "no items found"; a folder's direct children sync page by page instead of truncating at 10k; path case is folded only on case-insensitive filesystems and a case-only rename is applied in place (keeping progress); and duration / dimension backfill is keyed per file, so the second and later files of a session are written too
11. A picked local file whose listing path differs from the picker's path no longer throws out of the pick action: matching is normalised and a genuine miss plays nothing instead of defaulting to the folder's first row. FTP file names containing `&`, `#` or `=` survive both the listing and playback now that both ends share one encoder, and a legacy FTP address with a raw `&` is rebuilt verbatim
12. The dial and circle control-group centers now show the icon of the action configured for each center sector (play/pause, group switch) while keeping the time readout clear; the legacy all-sectors "toggle controls" default draws nothing, so four copies of one hint no longer crowd the centre. The tablet and wide-desktop bars, which an Android tablet resolves to at 1024dp, also carry the screen-lock toggle that only the mobile bar had
13. Scenario and Sub Audio state setters no longer resurrect a deleted workspace as a nameless saved scenario, a failed scenario header update fails the scenario instead of reporting a false success, and tag counts read retention-aware membership so an expired-but-unpurged member no longer inflates a count. A tag membership cutoff is the STRICTER of the caller's window and the tag's own retention
14. Internal: schema moves to v51 (v47-v51 migrations); the retired custom Sub Audio source rules are dropped rather than migrated, because tag membership is a tag view and no longer a scenario source; the paged play-queue UI and the always-off `playback.stepSeekMode` setting are removed; the desktop side dock mounts only in the meta era; dead code and stale docs were retired and the analyzer baseline was tidied. Existing installs gain their subtitle associations on the next scan or directory browse, and a Sub Audio workspace that carried custom rules keeps its position and repeat/shuffle but falls back to the reserved tag's view

### 更新日志

1. 屏幕锁定：手机控制栏、单手侧栏、平板 / 宽桌面控制栏和「更多」菜单新增锁定入口，在视频上压一层最顶层触摸护栏。锁定期间所有点按、滑动、长按、双击都被吞掉，不再落到手势层、控制栏或标题栏；锁定界面（标题 + 左右两侧各一个解锁按钮）以 showControl 的方式淡入淡出，横屏时避开摄像头挖孔，任一按钮即可解锁。返回键改为解除锁定而不是退出播放器，键盘快捷键同样被拦截，且锁不会在播放器销毁后残留
2. 副音现在是场景机制的第二个实例，而不再是独立的一套来源规则：候选列表就是保留标签「副音备选」的视图（与前景 tag 播放同一个视图），每个应用身份条目各自持有一对前景 / 副音工作区，因此自定义条目的副音列表与位置互相隔离，重启后会回到上次播放的那一项。队列面板与前景共用同一个分页场景浏览器，底层是解析流上的一个窗口，超大媒体库不需要整体物化；点击某一行播放的就是那一行；重复 / 随机归属副音工作区自身
3. 副音对齐改为由两条真实时长决定锚点，而不是存储的偏好：副音不短于视频 → 同刻；副音更短、但视频剩余时间能装进副音 → 尾部锚定（副音结尾落在视频结尾）；否则副音从 00:00 对齐到视频当前进度。规则在两个边界上连续，时长未知时退化为同刻；队列时长会真实探测（无法解析的行标红并给出说明与重试）；开启副音不再把播放进度拉回 0；「下一首」遵守关闭循环的设置。钉住的对齐偏移在跨文件续播后仍然成立，应用内「已知问题」说明了手动更新对齐与虚拟媒体换段对它的影响
4. 外挂字幕随媒体行持久化（schema v50）：所有由数据库解析的播放面（场景、tag、播放队列、媒体库标签页、虚拟媒体、搜索）现在都能提供并自动选中该文件的外挂字幕，而不再只有实时存储列表可以。字幕地址从当前存储记录重建，因此 WebDAV 的签名 query / fragment 与 FTP 端点变更都会被正确跟随，失效字幕会弹窗说明而不是静默失败。字幕与视频按「最长的点分名前缀」配对，`Show.S01E01.zh.ass` 不会再挂到 `Show.S02E01.mp4` 上；轨道面板显示字幕自己的文件名
5. Android SAF 单选文件有了真正的数据库身份（schema v51）：通过 ACTION_OPEN_DOCUMENT 打开的文件没有树路径，过去同一存储的每次单选都会塌缩到同一条空 path 行上，第二次直接覆盖第一次。现在以 document uri 作为规范路径，已有行会被重键（多余的空 path 行被合并删除），探测到的时长与进度写入真正被探测的那一行，场景的追加 / 覆盖选择器也不再过滤掉无 path 的 SAF 单选
6. 步进 seek 改用 mpv 原生的相对关键帧 seek：单击不再为一次精确 seek 付全额代价，连按也不再吞掉中间目标。显示与持久化的目标锚定在引擎上报的位置上，长按连发时不会落后画面；增量在媒体两端被钳制；尾部步进不会再落到时长本身（那会立刻触发播放完成）；进度按观测到的位置保存，而不是从未显示过的关键帧目标；fvp 后端与 media_kit 一样按关键帧步进。关键帧量化已写入「已知问题」
7. Windows 便携版自更新真正会执行：此前从 GUI 进程以 detached 方式启动 PowerShell，它一行都不执行就退出，于是「检查更新」只是关掉应用、什么都没换。现在移交走控制台，并在应用退出前预检更新脚本、安装包（非空 ZIP）与安装目录，不可写则保持应用打开并指明失败项；移交会留下记录，下次启动报告是否成功。更新脚本在解压前校验 ZIP（拒绝会逃出临时目录的条目）、清理自己的临时树，并在每条失败路径上重新启动 IRIS。下载写入每次尝试独立的临时文件后原子发布，传输受正文截止时间与超时熔断约束，移交前再次校验大小与 SHA256，因此被调包的文件无法安装
8. 更新校验不再可能 fail-open：载荷没有声明大小时以传输的 Content-Length 为准；「既无校验索引、也无声明大小」会被拒绝，而不是仅凭 PK 头就安装；索引存在但明确未列出该资产时拒绝下载；索引读不到时仍然允许下载，但进度窗口会写明「未校验摘要」
9. 设置迁移变得事务化且诚实：覆盖导入在单个事务里清空并重写场景，中途失败不会留下半套定义；无法编码的场景会计入该分节并触发「部分导出」确认，而不是产出一份「完整」但少了场景的备份；导出审计记录只在文件真正写完后写入；覆盖目标只按名称在「已保存场景」中匹配，导入不再可能改写内部的 Playing / Background 工作区，也不会再生成第二个内部行；显式条目保留 batch / media / sort 键；导入的排除规则不再覆盖其它场景的规则
10. 媒体库：单个读不了的条目（被锁文件、列目录中途消失的子项、无权限的子树）不再让整个目录变成「没有找到项目」；文件夹的直接子项改为逐页同步，不再在 1 万条处截断；路径大小写只在大小写不敏感的文件系统上折叠，仅大小写变化的改名就地生效（保留进度）；时长 / 分辨率回写改为按文件记账，一个会话里第二个及之后的文件也会写入
11. 选中本地文件时，即使选择器返回的路径与列表不一致也不会再抛异常中断：匹配改为规范化比较，真正未命中就不播放，而不是退回播放文件夹里的第一行。FTP 文件名里的 `&`、`#`、`=` 在列表与播放两端共用同一套编码后不再被截断，旧的、含裸 `&` 的 FTP 地址也能原样重建
12. 表盘与圆盘控制组的中心四区现在会显示该扇区所配置动作的图标（播放 / 暂停、切换控制组），并保持中央时间读数清爽；历史默认的「切换控制栏」不画图标，因此不再有四份相同提示挤在一起。Android 平板在 1024dp 下命中的平板栏与宽桌面栏，也补上了此前只有手机栏才有的屏幕锁定按钮
13. 场景与副音的状态 setter 不再把已删除的工作区复活成一个无名「已保存」场景；场景头部更新失败会如实失败，而不是回报成功；tag 计数读取遵守保留期的成员关系，已过期但未清理的成员不会再把计数撑大；tag 成员的截止时间是调用方窗口与该 tag 自身保留期中更严格的那个
14. 内部：schema 升到 v51（v47–v51 迁移）；已退役的副音自定义来源规则直接丢弃而不迁移，因为 tag 成员属于 tag 视图、不再是场景来源；移除无生产入口的分页播放队列 UI 与永远关闭的 `playback.stepSeekMode` 设置；桌面侧边坞只在元数据时代挂载；清理死代码与过期注释，并整理分析器基线。已有安装会在下一次扫描或浏览目录时补上字幕关联；带有自定义规则的副音工作区会保留位置与重复 / 随机设置，但列表回落到保留标签的视图

## v2.0.8

### Changelog

1. Scenario play queues gain per-row rescan actions in the desktop right-click menu, and a queue row can be opened in Explorer. Opening that menu no longer throws before it appears
2. Scenario sources are reconciled more honestly: explicit items already covered by a directory source are dropped, a non-recursive whole-storage source no longer covers deep explicit items, re-adding a stored non-recursive source recursively promotes it, and path case is folded only where the filesystem is case-insensitive (Windows drive/UNC and SMB)
3. Explicit-item queues are sorted, and after a scan you are prompted to source the rescanned folder instead of the queue being rebuilt silently
4. Step seeking is adaptive: a held fast-forward/rewind no longer drops steps, jumps back to a keyframe, or re-seeks an already-landed position, and a burst collapses cleanly on key release. The play queue keeps advancing after a desktop physical delete
5. Virtual-media pinning stays stable: groups that became infeasible are retained across a membership freeze, pinned chunks carry fresh library metadata, and the tick extent defaults to 7px with a 0-15 range, honoured on the phone ring dial as well
6. A desktop physical delete inside a merged (virtual) item is localised to the affected chunk instead of the whole rule
7. Windows Explorer integration: media rows expose "Open in Explorer", network (SMB/UNC) rows are revealed correctly, and Explorer is launched through ShellExecuteW
8. String cleanup: the scenario queue exclude/remove labels are clearer, and the library info dialog, the sort/scope menus and several hardcoded strings are localised
9. Internal: the pubspec build number is auto-synced with the Android versionCode, and device-verified development diagnostics were removed
10. Sub Audio is now the same tag play view the foreground uses, pinned to the "Background Voice Candidate" tag: its candidate list is that tag's membership and its order follows that tag's own view, so a fresh install shows the tag's content with no source to configure and the queue rows keep the video/audio distinction
11. The Sub Audio queue-sync "additions-only" mode now reconciles the running window instead of appending to a flat list, so a newly tagged video can no longer become unreachable or be silently dropped on a large library
12. Settings import matches overwrite targets by name among SAVED scenarios only, so it can no longer rewrite the internal Playing / Background workspaces
13. The retired custom Sub Audio source rules are dropped: tag membership is no longer a scenario source kind (it is a tag view), so the old rules have no equivalent and are not migrated; tag or folder sources are no longer configurable per workspace — Sub Audio always plays the "Background Voice Candidate" tag, and each entry keeps its own position

### 更新日志

1. 场景播放队列在桌面右键菜单中新增逐行重扫操作，队列行可「在资源管理器中打开」；该菜单也不再在弹出前抛异常
2. 场景来源的合并更诚实：已被目录来源覆盖的显式条目会被移除；非递归的整盘来源不再覆盖深处的显式条目；把已存的非递归来源重新按递归加入时会提升它；路径大小写只在文件系统不区分大小写时折叠（Windows 盘符/UNC 与 SMB）
3. 显式条目队列会排序；扫描后会提示为被重扫的文件夹指定来源，而不是静默重建队列
4. 步进快进自适应：按住快进/快退不再丢步、不再跳回关键帧或重复 seek 已经落地的位置，松开时连按会干净收敛；桌面物理删除后队列继续前进
5. 虚拟媒体固定保持稳定：失效的分组在成员冻结期间仍会保留，固定的分块携带最新的媒体库元数据；刻度默认 7px、范围扩展到 0-15，手机环形表盘同样生效
6. 合并（虚拟）条目内的桌面物理删除只作用于受影响的分块，而不是整条规则
7. Windows 资源管理器集成：媒体行新增「在资源管理器中打开」，网络（SMB/UNC）行可正确显示，并通过 ShellExecuteW 启动资源管理器
8. 文案清理：场景队列的排除/移除标签更清晰，媒体库信息对话框、排序/范围菜单以及若干硬编码字符串已本地化
9. 内部：pubspec 构建号与 Android versionCode 自动同步；移除已在真机验证的开发诊断
10. 副音现在与前景共用同一套 tag 播放视图，只是固定在「副音备选」标签上：候选列表就是该标签的成员，排序也跟随该标签自己的视图；因此全新安装即可看到内容、无需配置来源，队列行也保留视频/音频区分
11. 副音队列同步的「仅响应新增」模式改为重建当前窗口，而不再往扁平列表追加，因此新打 tag 的视频在大媒体库下不再无法切到或被静默丢弃
12. 设置导入的覆盖按名称只在已保存场景中匹配，不再可能改写内部的 Playing / Background 工作区
13. 副音已退役的自定义来源规则被舍弃：tag 成员不再是场景来源类型（现为 tag 视图），旧规则没有对应模型，因此不再迁移；工作区也不再提供按 tag 或文件夹配置来源——副音恒播放「副音备选」标签，每个 entry 各自保留自己的播放位置

## v2.0.7

### Changelog

1. Sub Audio picks up videos tagged while it is running: tag membership is announced from one funnel and folded into the candidate cache key, so the open queue panel reconciles instead of showing a launch-time snapshot. A new `bg.queueSyncMode` setting chooses between rebuilding the list and appending new items only
2. The video you are watching stays in the Sub Audio queue: the queue is now the complete candidate pool and the "cannot play the same file twice" rule lives only in the selection paths, so tagging the video on screen finally reaches the list. A refusal is explained in the panel instead of silently doing nothing
3. Sub Audio stays inside its activation scope: pausing or resuming on scope changes was read as a transport disagreement, so the video would be paused whenever Sub Audio was. The mirrors now stand down whenever Sub Audio is not applied to the media on screen, and a runtime with no loaded file is no longer treated as the master
4. Fullscreen queue isolation zones are adjustable on Windows: both control-bar shapes share one formula (bar height + a percentage of the playback-area height), so the picture-fullscreen right-edge summon strip stays reserved whether or not the bar is shown. Two new `window.*` settings cover the side-type panel (default 5%) and the normal long-strip bar (default 25%), and the summon strip no longer pops the queue over a mounted side panel
5. Fresh installs default to the right-side one-handed layout instead of a neutral bottom-centre bar; existing installs keep their persisted values
6. The transient speed window opens only on a deliberate horizontal slide, so finger jitter during a top-region long press no longer makes it indistinguishable from the bottom-region long press

### 更新日志

1. 副音可以接住运行期间新标记的视频：标签归属变更由单一入口播报并计入候选缓存键，已打开的队列面板会自行调和，而不是显示启动时的快照。新增 `bg.queueSyncMode` 设置，可在「重建列表」与「仅追加」之间选择
2. 正在观看的视频会留在副音队列里：队列现在是完整的候选池，「同一文件不能同时播放」的规则只存在于选择路径中，给正在看的视频打标签终于能进入列表。拒绝播放时会在面板里说明原因，而不是静默无反应
3. 副音守住自己的作用范围：作用范围变化时的暂停／恢复此前被读成「传输状态分歧」，于是副音在播时反而会暂停视频。现在只要副音未作用于屏幕上的媒体，监视器就会退让；没有载入文件的运行时不再算作主控
4. Windows 上全屏队列隔离区域可调：两种控制栏形态共用一套公式（栏高 + 播放区高度的百分比），画中画全屏的右侧召唤条无论控制栏是否显示都保持预留。新增两个 `window.*` 设置，分别对应侧型面板（默认 5%）与普通长条控制栏（默认 25%）；召唤条也不会再越过已挂载的侧型面板弹出队列
5. 全新安装默认使用右侧单手布局，不再是居中的底部横条；已有安装保持其已持久化的取值
6. 临时速度窗口仅在刻意的横向滑动时开启，顶部区域长按时的手指抖动不再让它与底部区域长按（打开常驻倍速窗口）无法区分

## v2.0.6

### Changelog

* The one-handed side panel was silently off on Android. The mount predicate had drifted into two spellings, and a cleanup consolidated it onto the desktop umbrella flag, which is false on a phone -- so the panel could never mount on a real device: the ring dial / arc / line scrubbers fell back to the plain circle slider, the panel docked bottom-centre instead of by the phone's own horizontal position, and the slider-type dialog began covering the very control it edits. The gate now covers every platform IRIS ships, and a test seam pins the supported-platform decision in a test rather than in a comment
* The legacy control bar and the More menu read the one-handed mode as "a side panel is on screen" although that bar renders a full-width linear bar, so the overlay hid it sideways (a full-width box shifted by one panel width stays on screen), squared off its corners, and reported a side panel to the sub-audio align editor; the slider-type dialog squeezed itself into a 240px strip that avoided nothing. Both now ask a layout-level authority instead of re-deriving the answer
* Four independent defects in the side panel's drag limits, hide translation and anchor persistence: on a window smaller than the fixed panel floor the drag threw `ArgumentError` (not only in debug); the sub-audio quick column is magnetically attached outside the panel, so a horizontal hide stranded it on screen; the panel box is widened past the drag width by the dial floor, which the hide translation never applied; and the position was persisted without its paired handedness, so a hard restart kept the position and silently reverted the ring mirroring
* A centred panel shrinks both free strips at once, so a panel dragged towards the window edge handed the settings card an unreadable sliver that still covered the control it edits. Below a usable strip the card now takes the full safe screen; the boundary is pinned exactly so the constant cannot drift into a rounding band
* The settings card's drag base was a `useState` seed that only ever got clamped, so a 9-grid re-anchor made the next header drag snap it back -- 76px on an 800px window. It now uses the position actually drawn
* With the legacy control bar active, a vertical position of top/middle parked the bar against the top edge while its hide slid it down, dragging a full-width bar across the whole video on every hide and publishing a top-of-screen rect to the playlist dock
* The side-panel settings dialog reserved a strip for a panel that might not exist, ignored where the panel really is on desktop, and never rebuilt when the desktop 9-grid anchor changed. It now asks the same anchor authority the overlay aligns with, and budgets the sub-audio quick strip off the bar's real layout zone instead of the raw window width
* Every label in the side-panel card named its subject but not its effect: the corner-hide row never said it picks the slide-out direction when the panel auto-hides, the bar-position knob had no 0%/100% semantics, and the scrubber knobs borrowed the other design's vocabulary. Longer copy overflowed the 380px card by 165px in English; the pickers now size to their field, which protects any long translation
* A phone has its own corner-hide direction and its own entry. It was previously in force on a phone with no way to change it, and shared with the desktop, so a desktop choice could reach a phone through settings transfer and leave the panel sliding in a direction the phone could not undo
* A rapid fast-forward / rewind burst painted nothing but the last target: mpv keeps only the newest seek target while one is in flight, so the fixed 120ms cadence let each new request supersede the one still decoding (41 presses, about half landing, `+3+6+9+12` showing only 12). Seeking is now a chain that keeps one engine seek in flight and issues the next only after the previous target was observed landing, holds a landed frame long enough to be visible, and drops the oldest pending target when a held key outpaces the painter. Measured 216 presses -> 206 issued -> 205 landed, 95% of presses painted; lighter content paints 5-6 steps/s and drops nothing
* A held or continuously re-tapped step stopped advancing altogether: the burst had switched mpv to inexact seek, which lands on the keyframe *before* the target, so the picture played a moment at the new spot and then jumped back and re-showed the previous GOP. Every step now lands on the position it asked for
* Stopping after a burst no longer re-seeks a position that had already landed, which cost an extra decoder discontinuity at exactly the moment the user let go
* A whole-state `AppState` subscription is not an inert read -- any mutation re-ran the consuming widget. The controls overlay sat over the entire video with one, dragging the title bar and control bar along on every write, including the per-frame transient-rate write a speed-gesture drag makes, for a field the overlay renders nowhere. Narrowed across the overlay, the circle panel, the gesture overlay, the OSD, the ring-dial style control and the legacy dialog; a test now fails if any widget takes a whole-state AppState subscription again
* The sub-audio feature gate was read bare in two places and its host is `const` in the player Stack, so switching legacy storage off left a still-draggable, still-tappable card on screen. Both now take their own composite subscription, matching every other gate reader
* The bar title's `[cur/total]` prefix and the play-queue total were read as bare getters. In search mode the published state is a synthetic single item, so the total exists only on a notifier -- a search or filter moving the total between 1 and N left the title frozen while the control bar had already moved. Both now subscribe
* The storages page could render a completely blank list even though the local disk had been enumerated and persisted. Three independent causes: the display merge cancelled every matched disk out (a scanned entry and its persisted twin share both the generated id and the volume id, so a disk present in both lists produced zero tiles); the discovery died on hook init, where any inherited-widget lookup asserts; and it could write before the store had loaded, so the write was dropped and then overwritten
* Local-disk discovery and persistence lived only in the list widget, which the page bypasses whenever a storage is restored from the previous session -- so after the first run the discovery never executed again and no local storage was generated. It now runs from the popup root, deduplicated, idempotent, retried once after a failed run, and matching against both the database and the live store so a disk is never re-added as a duplicate
* A refused local read was indistinguishable from an empty directory: the listing swallowed the filesystem exception, and Android scoped storage hides an unreadable directory without throwing at all. A denial is now classified as a permission problem with its own message, drops the cached permission state so the grant surface appears, and reloads once granted -- instead of showing "no items found". The Android probes are bounded by a timeout and degrade to internal storage on any error, so an unresponsive channel can never turn into an empty list
* The release repository moved to a new account, so the address compiled into published builds began answering with a rename redirect before it ever named a tag -- and the update check read that hop as an unreadable release page, turning every check into a visible failure. The check now asks the moved probe in turn, bounded to three hops, so a build that predates the rename resolves through the redirect GitHub already left behind. A sign-in challenge and the repository root still fail loudly
* The one-handed slider type is no longer dropped when settings move between a desktop and a phone: the transfer policy classified it as phone-only, but it also drives the desktop one-handed side panel
* Virtual-media segment wording is now "own segment" throughout
* Removed two dead More-menu entries that were computed and never read, along with the store subscription only they needed

### 更新日志

* 单手侧边面板在 Android 上一直是关闭的。挂载判定此前已经漂移成两种写法，某次清理又把它统一到了「桌面」这个总开关上——而手机不是桌面宿主，于是真机上永远挂不上：环形 / 弧形 / 直线三种单手进度条退回普通圆盘滑块，面板不再按手机的横向位置停靠而是贴底居中，滑块样式对话框开始盖住它自己要编辑的控件。现在该判定覆盖 IRIS 实际发布的全部平台，并把这个平台判定写进测试而不是注释
* 传统控制栏和更多菜单把「单手模式」直接读成「屏幕上有侧栏」，可那条栏其实渲染的是整幅宽度的线性栏：于是覆盖层把它往侧面收（整宽的框平移一个栏宽仍在屏内）、把圆角切成侧栏样式、并向副音对齐编辑器报告「是侧栏」；滑块样式对话框则把自己挤进 240px 的一条窄缝，避让的对象并不存在。两处现在都改问一个「布局层」的判定，不再各自重新推导
* 侧边面板的拖拽边界、隐藏位移和位置持久化存在四个独立缺陷：窗口小于面板固定下限时拖拽会抛 `ArgumentError`（不只是 debug）；副音快捷列是磁吸在面板外侧的，横向隐藏后会滞留在屏幕上；面板框会因为表盘下限而比拖拽宽度更宽，隐藏位移从未套用这个更宽的尺寸；位置被持久化时没有连同配对的左右手性一起存，硬重启后位置还在、环形镜像却悄悄退回
* 居中面板会同时收窄左右两条可用边，把面板拖向窗口边缘时设置卡片会拿到一条读不了、却仍然盖住它要编辑的控件的碎条。低于可用宽度时卡片现在改用整块安全区域；边界值被精确钉住，常量不会漂进某个舍入区间
* 设置卡片的拖拽基线取自一个只被夹紧过的 `useState` 种子值，所以九宫格重新定位后，下一次拖标题栏会把它弹回原处——800px 窗口上实测 76px。现在用的是真正画出来的位置
* 传统控制栏激活时，纵向位置为上／中会把栏停在屏幕顶边，而隐藏时又向下滑，整幅宽度的栏每次隐藏都横穿整个视频，还会向播放列表坞发布一个屏幕顶部的矩形
* 侧栏设置对话框为一个可能并不存在的面板预留边距，桌面上忽略了面板的真实位置，而且九宫格锚点变化后不会重建。现在它问的是覆盖层对齐所用的同一个锚点判定，副音快捷条也改为按控制栏真实的布局区（而非窗口原始宽度）来分配
* 侧栏卡片里每一行文案都只说了对象、没说效果：角落隐藏行从没说它决定的是自动隐藏时的滑出方向，栏位置旋钮没有 0%／100% 的语义，两个滑块旋钮还借用了另一种设计的词汇。更长的文案在英文下超出 380px 卡片 165px；现在三个选择器都按输入框宽度定尺寸，这对任何更长的翻译同样有效
* 手机有了自己的角落隐藏方向和自己的入口。此前它在手机上一直生效却无处可改，且与桌面共用一项，于是通过设置同步传过去的桌面选择会让手机面板朝一个手机自己无法撤销的方向滑出
* 快速连按快进／快退只画出最后一个目标：mpv 在一次 seek 进行中只保留最新的目标，固定 120ms 的节流让每个新请求都顶掉仍在解码的那个（41 次按键约半数落地，`+3+6+9+12` 只显示 12）。现在 seek 是一条链：同时只有一次引擎 seek 在飞，上一个目标被观测到落地后才发出下一个，落地的画面会停留足够长的时间让人看见，按住不放超过绘制速度时丢弃最旧的待处理目标。实测 216 次按键 → 发出 206 → 落地 205，95% 的按键被画出；内容较轻时可画出 5–6 步/秒且不丢弃
* 按住或连续重按的步进曾完全不再前进：连按会把 mpv 切到非精确 seek，而它落在目标之前的关键帧上，于是画面在新位置闪一下就跳回去、重新播放上一个 GOP。现在每一步都落在它请求的位置上
* 连按后松手不再重新 seek 已经落地的位置——那会在用户恰好停下的瞬间多付一次解码器中断
* 对整个 `AppState` 的订阅不是惰性读取：任何一次变更都会重跑消费它的控件。控制覆盖层就压在整幅视频之上，带着一个这样的订阅，于是每次写入都拖着标题栏和控制栏一起重建——包括倍速手势拖动时每帧写入的临时速率，而这个字段覆盖层根本不渲染。现已把覆盖层、圆盘面板、手势覆盖层、OSD、环形表盘样式控件和传统对话框逐个收窄；并新增测试，任何控件再次对整个 AppState 订阅都会失败
* 副音功能开关有两处是裸读取，而它的宿主在播放器 Stack 里是 `const` 的，祖先重建不会重跑它的 build：关掉传统存储后，屏幕上会留下一张仍可拖动、仍可点击的卡片。两处现在都各自持有组合订阅，与其它所有开关读取方一致
* 标题栏的 `[cur/total]` 前缀和播放队列总数是按裸 getter 读取的。搜索模式下发布出去的状态是合成的单条，总数只存在于一个通知器上——搜索或筛选让总数在 1 和 N 之间变化时，标题栏会冻住不动，而控制栏早已更新。两处现在都改为订阅
* 存储页面可能整片空白，尽管本地磁盘已经被枚举并持久化。背后有三个独立原因：展示层的合并把每一个匹配上的磁盘都抵消掉了（扫描到的条目与它持久化的孪生条目同时共享生成的 id 和卷 id，于是一个同时存在于两份列表里的磁盘产出零块磁贴）；发现流程在 hook 初始化时崩溃，因为那里任何 InheritedWidget 查询都会断言；以及它可能在 store 加载完成前就写入，于是写入被丢弃、随后又被覆盖
* 本地磁盘的发现与持久化只存在于列表组件里，而只要有存储从上次会话恢复，页面就会完全绕开它——于是首次运行之后发现流程再也不执行，永远不会生成任何本地存储。现在它从弹窗根节点运行，去重、幂等、失败后重试一次，并同时比对数据库与实时 store，磁盘不会被重复添加
* 被拒绝的本地读取与空目录无法区分：列目录吞掉了文件系统异常，而 Android 分区存储会把读不了的目录藏起来、根本不抛错。现在权限拒绝会被归类为权限问题并给出专门文案，同时丢弃缓存的权限状态以便授权入口出现，授权后自动重载——而不是显示「没有找到项目」。Android 探测带超时上限且任何错误都退化为内部存储，一个无响应的通道再也不会变成一份空列表
* 发布仓库迁到了新账号，因此已发布版本里编译进去的地址在给出 tag 之前会先返回一个改名重定向——而更新检查把这一跳读成了「发行页无法读取」，于是每次检查都变成一次可见的失败。现在检查会接着询问被重定向到的探测，最多三跳，因此在改名之前发布的版本也能顺着 GitHub 已经留下的重定向正常解析。登录挑战和仓库根目录仍然会明确报错
* 设置在桌面与手机之间同步时不再丢掉单手滑块类型：传输策略把它判为仅手机，但桌面单手侧栏同样由它驱动
* 虚拟媒体的片段文案统一改为「自有片段」
* 移除了更多菜单里两个算了却从未被读取的死条目，以及只有它们才需要的 store 订阅

## v2.0.5

### Changelog

* In-app update check against the public release repository, run manually from the About page: the newest tag is read without spending API quota, the package is chosen for the running build (ABI-specific on Android, ZIP for the portable Windows edition, installer otherwise), verified against the published byte count and `SHA256SUMS.txt` before anything is launched, and an abandoned or cancelled transfer is deleted instead of left behind
* Update failures say what actually happened: a refused, throttled or broken host is no longer reported as "you are up to date", and a network refusal, a timeout, an unreadable release page, a missing package, a wrong size, a bad digest and a full disk each get their own advice
* The update row is hidden where it cannot work: a Microsoft Store package and any platform the updater cannot serve no longer offer a dead end
* Remote storage connections: one connect-retry loop shared by the tile tap and the scan preflight, so a retry is no longer swallowed by the lock the previous attempt still held; a slow connect shows a progress surface that names the host being tried and can be abandoned at any point
* Recursive scan: a wildcard WebDAV root that lists empty is re-resolved once, and a host that still cannot be reached is reported as unreachable rather than as an empty directory, so a scan can no longer purge a storage's snapshot
* Player bar `[cur/total]`: the position is published through a shared signal with per-context ownership, so a scenario list tap, an external feed (history, browser, open file/link, share intent), a sub-audio roll and a resume all show the position of what is actually playing

### 更新日志

* 应用内更新检查：关于页手动检查公仓 release，不消耗 API 配额；按当前构建选择安装包（安卓按 ABI、便携版选 ZIP、安装版选安装器），启动前按发布字节数与 `SHA256SUMS.txt` 校验，被放弃或取消的下载会被删除而不是留在本地
* 更新失败会如实说明：被拒绝、被限流或 GitHub 故障不再被报成「已是最新」；网络不通、超时、发布页不可读、没有可用安装包、大小不符、校验不符、磁盘空间不足各有对应的处理建议
* 更新入口在无法工作的地方隐藏：微软商店版以及更新器不支持的平台不再给出死路
* 远程存储连接：列表点击与扫描前置共用同一个「连接—重试」循环，重试不再被上一次尝试持有的锁吞掉；慢连接会显示进度界面，标出正在尝试的主机，并可随时放弃
* 递归扫描：通配符 WebDAV 根目录列空后会重解析一次，仍无法连上的主机报为不可达而不是空目录，扫描不会再因此清空存储快照
* 播放栏 `[cur/total]`：位置改为带逐上下文归属的共享信号，场景列表点击、外部片单（历史、浏览器、打开文件/链接、分享意图）、副音跳转与断点恢复都显示真正在播的那一项

## v2.0.4

### Changelog

* Scenario play queue gains selectable layouts: a compact V2 single row, plus a V3 floating grid pinned to two rows, with per-screen-shape defaults that are remembered per shape
* Page-jump dialog: first / last page shortcuts, a narrower form that parks out of the way on phones, and a smaller go-to-current crosshair in every layout
* Browser page sizes read back from disk are clamped, so a stale or hand-edited value can no longer produce an unusable page
* A sort-menu tap no longer dismisses the page it belongs to (play queue, scenario preview, settings), and the chosen order field is what gets marked instead of the rule that was captured
* Settings no longer get lost after the 2.0.3 regressions: keyboard-form geometry persists through the canonical shell, and AUX domains are rehydrated after snapshot round-trips, with the `form.` domain carried through settings export / import

### 更新日志

* 场景播放队列新增可选布局：紧凑的 V2 单行，以及固定为两行的 V3 悬浮网格；每种屏幕形态有各自的默认值并按形态记忆
* 跳页对话框：新增首页 / 末页快捷按钮，手机上表单更窄并可停靠收起，各布局下的「定位当前」十字都缩小了
* 浏览器读取磁盘上的分页大小时做钳制，陈旧或被手改的值不会再产生不可用的页码
* 点击排序菜单不再把所在页面一起关掉（播放队列、场景预览、设置），并且标记的是所选排序字段而不是捕获到的规则
* 修复 2.0.3 带来的设置丢失回归：键盘表单几何通过统一外壳持久化，AUX 域在快照往返后重新水合，设置导入导出也会带上 `form.` 域

## v2.0.3

### Changelog

* Desktop control bar rebuilt around adaptive layout kinds (button row, overflow slots) with a floating control-group switch, only one control group shown at a time, and the left/right button grouping restored
* Scan reliability: a finished scan always converges so it can no longer block playback; storage-root rows become playable after a scan; subfolder-base storages get a root scan-done stamp; absolute-form root phantoms are healed; `getRootNode` reads only the storage-root container
* Scenario playback: the queue refreshes after scans, the scan gate is hardened, and only a single scan-completion dialog is surfaced
* Scenario queue ordering: the modified-date order is now flat, precise and stable, backed by millisecond timestamps (schema v46, new migration)
* Player exit goes through one durable `AppExit` path
* Defaults and polish: the fresh-install side scrubber uses the ring dial, the preset pills share one size and the wheel is dropped on desktop, and the About / known-issues texts are clearer

### 更新日志

* 桌面控制栏按自适应布局类型重构（按钮行 / 溢出槽位），新增悬浮控制组切换；同一时间只显示一个控制组，并恢复左右按键分组
* 扫描可靠性：扫描结束必定收敛，不再阻塞播放；扫描后存储根行可直接播放；子文件夹作为根时补上根扫描完成标记；修复绝对路径形式的根幻影；`getRootNode` 只读取存储根容器
* 场景播放：扫描后刷新队列、加固扫描闸门，并且只弹一次扫描完成对话框
* 场景队列排序：修改时间排序改为扁平、精确、稳定，底层改用毫秒时间戳（schema v46，新增迁移）
* 播放器退出统一走一条可靠的 `AppExit` 路径
* 默认值与打磨：全新安装的侧边拖动默认使用圆环表盘；预设药丸统一尺寸、桌面端去掉滚轮；关于页 / 已知问题文案更准确

## v2.0.2

### Changelog

* Playback-speed picker overhaul: `rateMode` now switches the picker content between slider, scrub, ruler and card, all three pickers live in one draggable card, plus a compact big-digit dual-wheel dial with a decimal point, uniform preset chips, and a speed entry in the More menu when the bar has no rate button
* Storage passwords: rows whose password cannot be decrypted are no longer degraded or rewritten; a locked-password dialog explains the state, and the storage popup closes only after playback actually starts
* Database migrations: failures are rethrown instead of stamping the schema version, so a broken migration can never be silently marked as applied
* Tag play: member paths resolve against relative `media_nodes` rows, and the pin-preset name survives widget rebuilds
* Playback tools: the frame-tools panel remembers its position as a fraction of the viewport

### 更新日志

* 播放速度选择器重做：`rateMode` 现在切换的是同一按钮的选择器内容——滑杆 / 拖动 / 刻度尺 / 卡片，三种选择器整合进一张可拖拽卡片，并新增带小数点的双轮大数字表盘、预设芯片对齐统一；控制栏没有倍速按钮时在「更多」里补上入口
* 存储密码：无法解密的行不再被降级或改写，新增「密码已锁定」说明弹窗；存储弹窗只在真正开始播放后才关闭
* 数据库迁移：失败改为抛出异常而不是写入版本号，避免损坏的迁移被静默标记为已完成
* 标签播放：成员路径改为按相对 `media_nodes` 行解析；固定预设名称在组件重建后不再丢失
* 播放工具：逐帧工具面板以视口比例记住位置

## v2.0.1

### Changelog

* Secondary-audio source manager staged into the play queue: built-in rule guards, source-pool invalidation on confirm, clearer idle-state guidance
* One-handed button bar rebalanced and given a draggable position knob
* Phone-portrait bottom-bar alignment settings; the floating switch button is now split by orientation
* Metadata-driven dual-wheel playback speed picker
* Media library: folder quick-adds for the audio source list and the virtual-media merge editor
* Scenario playback re-resolves after definitions are edited from Manage / Browse
* Screenshot and frame-step fixes: reject unwritable folders, probe the picked directory, prefer the longest storage base, localise failure messages, clamp the panel on resize
* Keep the minimal progress bar on the foreground while sub-audio control is active, and clamp the sub-audio seek buffer to the slider bounds

### 更新日志

* 副音源管理器分阶段接入播放队列：内置规则保护、确认后失效源池、空闲状态提示更明确
* 单手按钮栏重新配平，并新增可拖拽的位置旋钮
* 手机竖屏底栏对齐设置；悬浮开关按钮按横竖屏拆分显示
* 元数据驱动的双轮播放速度选择器
* 媒体库：音频源列表与虚拟媒体合并编辑器支持文件夹快捷添加
* 场景播放：从管理/浏览页修改定义后重新解析播放
* 截图与逐帧修复：拒绝不可写目录、探测所选文件夹、优先取最长存储根、失败提示本地化、缩放时面板限位
* 副音控制期间前台保留极简进度条，副音 seek 缓冲限制在滑块范围内

## v2.0.0

### Changelog

* Second-development release on top of upstream IRIS
* Metadata-driven settings engine (database-persisted, importable/exportable)
* Scenario playback: named, reusable play plans (override / append / batch)
* Virtual media rules and merged playback
* Tag virtual collections with a numeric command syntax
* Secondary-audio synchronized playback (second track + A-P-B time mapping)
* MediaDb library (recursive/resumable scan, path tree, standalone search)
* PotPlayer desktop key scheme, custom keybinds, A-B loop
* Desktop context menu, side playlist, keyboard OSD
* WebDAV wildcard-host auto-discovery
* Screenshot / frame-step / open-with, settings import-export with password audit
* Windows portable edition with a one-click ZIP updater
* Versioned release artifact file names

### 更新日志

* 基于上游 IRIS 的二次开发版本
* 元数据驱动的设置引擎（数据库持久化，可导入导出）
* 场景播放：命名可复用的播放计划（覆盖 / 追加 / 批量生成）
* 虚拟媒体规则与合并播放
* Tag 虚拟合集与数字命令语法
* 副音同步播放（第二轨 + A-P-B 时间映射）
* MediaDb 媒体库（递归/断点续扫、路径树、独立搜索）
* PotPlayer 桌面键位方案、可自定义键位、A-B 区段循环
* 桌面右键菜单、侧边播放列表、键盘 OSD
* WebDAV 通配符主机自动发现
* 截图 / 逐帧 / 打开方式、设置导入导出与密码审计
* Windows 便携版与一键 ZIP 更新脚本
* 发布产物文件名带版本号

## v1.5.2

### Changelog

* Migrate to MPL-2.0 license
* Add more media type support
* Fix key open subtitle and audio track issue
* Fix popup layer cannot be closed with `Esc` key issue

### 更新日志

* 迁移到 MPL-2.0 许可证
* 添加更多媒体类型支持
* 修复按键打开字幕和音频轨道的问题
* 修复弹出层无法使用 `Esc` 键关闭的问题

## v1.5.1

### Changelog

* Adjusted the playback control bar style in compact layout
* Clicking “Check update” in the Microsoft Store version redirects to the Store page
* Fixed forward and backward issues

### 更新日志

* 调整了紧凑布局下的播放控制栏样式
* 微软商店版本中点击检查更新将跳转至商店页面
* 修复了快退快进的问题

## v1.5.0

### Changelog

* Updated app icon
* Added a stop and an exit button
* Added a playback-speed selector that activates with a touch-and-hold gesture
* Fixed URI handling
* Improved stability and performance

### 更新日志

* 更换应用图标
* 添加停止按钮和退出按钮
* 添加触控长按激活的播放速度选择器
* 修复 uri 处理
* 优化了稳定性和性能

## v1.4.2

### Changelog

* Fix audio cover issue
* Improve uri handling

### 更新日志

* 修复音频封面问题
* 改进 uri 处理

## v1.4.1

### Changelog

* Dynamic FTP streaming url

### 更新日志

* FTP 串流使用动态 url

## v1.4.0

### Changelog

* Supports FTP storage
* Supports adding local folders to the storage list
* Storage list support remote disk and network shortcuts on Windows
* Add Windows installer

### 更新日志

* 支持 FTP 存储
* 支持添加本地文件夹到存储列表
* Windows 版本存储列表支持远程磁盘和网络快捷方式
* 添加 Windows 版本安装器

## v1.3.4

### Changelog

* The Android version allows you to set the screen orientation.
* Add playback speed button.
* Add hotkeys: Step forward `+`, Step backward `-`.

### 更新日志

* 安卓版本可以设置屏幕方向。
* 添加播放速度按钮。
* 添加快捷键：帧进 `+`，帧退 `-`。

## v1.3.3

### Changelog

* Fix issue of not being able to continue playback after startup

### 更新日志

* 修复启动后无法继续播放的问题

## v1.3.2

### Changelog

* Support for custom https ports when adding WebDAV storage

### 更新日志

* 添加 WebDAV 存储时支持自定义 https 端口

## v1.3.1

### Changelog

* The data save location for the Windows version has been changed to `C:\Users\<user>\AppData\Roaming\nini22P\iris`
* Updated upstream dependencies and fixed the issue with switching subtitles in the FVP player backend

### 更新日志

* Windows 版本数据保存位置已修改为 `C:\Users\<user>\AppData\Roaming\nini22P\iris`
* 更新上游依赖，修复 FVP 播放器后端切换字幕的问题

## v1.3.0

### Changelog

* Add [FVP](https://github.com/wang-bin/fvp) player backend (Experimental, with unknown bugs)
* Adding volume adjust
* Add file sort
* Add hotkeys: Volume up ( `Arrow Up` ), Volume down ( `Arrow Down` ), Volume mute ( `Ctrl + M` ), Toggle always on top ( `F10` ), Close currently media file ( `Ctrl + C` ), Exit application ( `Alt + X` )
* Improved some visual effects

### 更新日志

* 添加 [FVP](https://github.com/wang-bin/fvp) 播放器后端（实验性，有未知bug）
* 添加音量调整
* 添加文件排序
* 添加快捷键：提升音量（ `Arrow Up` ）、降低音量（ `Arrow Down` ）、静音（`Ctrl + M`）、切换窗口置顶（ `F10` ）、关闭当前媒体文件（ `Ctrl + C` ）、退出应用（ `Alt + X` ）
* 改进了部分视觉效果

## v1.2.1

### Changelog

* Split APKs by architecture to reduce installation size.

### 更新日志

* 拆分不同架构的 APK 以减小安装包大小

## v1.2.0

### Changelog

* Support jumping to video playback from external clicks (Windows version can play by command line or dragging files to the window)
* Support adjusting brightness and volume gestures (Brightness gestures are not available on Windows version)
* Support playing online links
* Add an option to always start playback from the beginning
* On Android 11 and above, file reading is changed to using the "Manage All Files" permission
* Improved WebDAV connection test function
* Improved some visual effects

### 更新日志

* 支持从外部点击视频跳转播放（Windows 版本可以通过命令行或者拖拽文件到窗口播放）
* 支持调整亮度和音量手势（Windows 版本调整亮度手势不可用）
* 支持播放在线链接
* 添加总是从头开始播放的选项
* Android 11 以上读取文件时改为使用 `管理所有文件` 权限
* 改进 WebDAV 测试连接功能
* 改进了部分视觉效果

## v1.1.1

### Changelog

* Restore old update method for windows version (Double-click the `iris-updater.bat` in the same directory as the executable file to upgrade if you have problems updating.)

### 更新日志

* windows 版本恢复为旧的更新方式（更新出问题的可双击打开可执行文件同级目录下的 `iris-updater.bat` 升级）

## v1.1.0

### Breaking Changes

* All configurations will be cleared. Please reconfigure

### Changlog

* Display all local storage
* Support playback history
* Support random playback
* Support loop playback
* Support video zoom

### 重大变更

* 所有配置将被清空，请重新配置

### 更新日志

* 显示所有本地存储
* 支持播放历史
* 支持随机播放
* 支持循环播放
* 支持视频缩放

## v1.0.3

### Changelog

* Improve Windows version installation updates
* Fixes an issue where subtitles may not be found

### 更新日志

* 改进 Windows 版本安装更新
* 修复可能无法找到字幕的问题

## v1.0.2

### Changelog

* Support for switching built-in audio tracks
* Reduce package size for Windows version

### 更新日志

* 支持切换内置音轨
* 减小 Windows 版本包体大小

## v1.0.1

### Changelog

* Windows version support auto update

### 更新日志

* Windows 版本支持自动更新

## v1.0.0

### Changelog

* Supports WebDAV and local storage video playback

### 更新日志

* 支持 WebDAV 和本地存储视频播放
