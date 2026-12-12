# 小柴守站 · 角色设定稿与素材台账

> 建立日期：2026-11-28 ｜ 适用：`com.vic.xiaochai.guard`
> **本文件同时作为 AI 生成素材的创作留痕台账（权属举证用），请勿删除。**
> 关联文档：`节假日装扮体系设计.md`、`国内测试分发与国区上架路径.md`

---

## 0. 状态说明：形象不是从零定的

工程里**早就有定稿的柴犬形象**：

- `AppStore/iOS/Resources/mascot_alert.jpg`（惊醒态，768×768）
- `AppStore/iOS/Resources/mascot_sleeping.jpg`（打盹态，768×768）
- 另有 `mascot_sleeping.mp4` / `mascot_alert.mp4` 两段动画
- 按 `MascotState = ready / riding / approaching / arrived` 四态切换（`VerifyDemo/UI实现说明.md`）

来源为 MiniMax `image-01`，固定 768×768、同 seed 保证同一只狗。所以本轮**只是补齐「四视图 + 头肩特写」这套角色设定稿**，用于后续生成视频时锁一致性，不是重新设计角色。

> ⚠️ **本轮的一次返工**：第一轮没先查工程资产，另起炉灶生成了一版扁平矢量柴犬（带额心菱形斑）。它跟 App 里那只 3D 毛绒狗**不是同一只**，已降级到 `候选方向B_扁平矢量/`，**未采用**。若将来真要改走扁平矢量风，那是「形象改版」，必须连同 App 内全部 mascot 图、两段动画、启动屏一起换，不能只换设定稿。
>
> 这条对任何已有角色资产的项目都成立：**做设定稿前先找已定稿的主形象，别让 AI 替你重新定义角色。**

---

## 1. 正稿套装（三件套）

| 文件 | 尺寸 | 作用 | 来源 |
| --- | --- | --- | --- |
| `01_正稿_四视图_3D毛绒.png` | 1536×1024 | turnaround：FRONT / 3/4 / SIDE / BACK，锁轮廓与比例 | 本轮图生图生成 |
| `02_正稿_头肩大头像_惊醒态.jpg` | 768×768 | 头肩特写 / 主形象锚点 | **复用**工程既有资产 |
| `03_正稿_表情参考_打盹态.jpg` | 768×768 | 表情与状态参考 | **复用**工程既有资产 |

`02` 本身就是标准的头肩大头像，不重复生成。三张合起来覆盖「正面 / 斜前 / 侧面 / 背面 / 头肩特写」五个视角。

### 关于「三视图 / 四视图」的术语

你说的「正面、背面、侧面 + 一个头肩大头像」，行业里准确叫法是 **三视图 turnaround（前 / 侧 / 背）+ 头部特写**，合起来属于 **model sheet（角色设定稿 / 模型表）**。

而标准的「四视图 four-view」第四格是 **3/4 斜前视角**——不是头肩特写。3/4 视角恰恰是图生视频里转身镜头最需要的插值支点，所以正稿给的是「四视图 + 头肩特写」，比原本要的多一格，且术语对齐行业。

**为什么非得有设定稿**：图像模型没有记忆，每次生成都从零开始。跨镜头「同一只狗」不是模型能维持的，得由你提供一份可反复传入的视觉合约。

### 还缺一块（用户这轮没提，但建议补）

到站提醒 App 是**状态驱动**的（打盹 → 惊醒 → 开心），所以 **expression sheet（表情板）** 比多一个角度更值钱：中性 / 打盹 / 半醒 / 惊醒 / 开心 / 困惑，六格同一张脸。现有 `02`/`03` 只覆盖了其中两态。等形象方向确认后再补，成本很低。

---

## 2. 角色圣经（每次生成视频都原样贴这段）

以**定稿图为准**书写，不照抄提示词（生成时模型把「杏仁眼」画成了闭眼微笑的扁平稿；正稿是圆眼，以正稿为准）。

### Immutable traits（绝不许变）

- 品种：幼年柴犬，圆润幼犬比例，短腿、蓬松
- 渲染：3D 毛绒质感，可见细软绒毛，柔和次表面暖光；**不是**扁平矢量、不是写实照片
- 毛色：头顶、耳外侧、背部、四肢、尾巴 = 暖橘金；脸颊、口鼻、胸口、腹部、耳内、眉点、脚趾 = 奶油白
- 两道短浅色眉点，位于双眼上方
- 立耳，圆润三角形，耳内浅色绒毛
- 眼：惊醒态 = 大而圆的深棕玻璃眼 + 白色高光；打盹态 = 闭眼弯弧微笑
- 鼻：圆润黑色；嘴：细小的微笑线
- 尾巴：蓬松卷尾，侧面与背面可见
- **无任何项圈、帽子、围巾、衣服、配饰** —— 这是**裸版基础形象**

### Mutable traits（可随状态 / 节日变）

- 眼睛开合、嘴角弧度、耳姿、身体姿态（趴卧 / 坐姿 / 站立）
- 头饰层、服饰层、特效层、UI 配色 —— 全部作为**独立叠加层**，不写进基础形象

### 色票（归纳近似值，最终以定稿图吸管取值为准）

| 语义 | 建议 HEX | 说明 |
| --- | --- | --- |
| 主毛色 橘金 | `#E9A24B` | 受光面偏 `#FBC86B` |
| 毛色阴影 | `#B9742F` | 背光、耳内深部 |
| 奶油白 | `#F7EBD9` | 脸颊 / 胸口 / 眉点 |
| 鼻 / 瞳孔 | `#2A1B14` | 近黑暖褐 |
| 背景暖黄 | `#F4BC5F` | 现有资产背景；设定稿用淡奶油纯色 |

> 3D 渲染的颜色随光照变化，HEX 只能当设计锚点，不能当严格工业色号。设定稿要求「写数值而不是每次凭记忆吸管」，所以等形象最终定版后，请从定稿图取一组固定值写死在这里。

### 风格关键词（生成时一并贴）

```
3D fluffy render, soft studio lighting, warm subsurface scattering,
fine fur strands, chubby shiba inu puppy, cream-white muzzle and chest,
orange-golden back and head, curled tail, no accessories,
plain light cream background, even lighting
```

---

## 3. 怎么用这套稿生成视频

1. 传 `01` 作为**角色外观参考**（管轮廓与全身比例），传 `02` 作为**脸部特写参考**（管五官）。明确分工，别指望一张图解决所有事。
2. 每次 prompt 末尾贴第 2 节的固定文字锚点 —— 它能兜住图像参考遗漏的偏差。
3. 只改「环境 / 动作 / 镜头」，明确写「不改变角色身份」。
4. **装扮是独立参考图 / 独立图层**，不要把「圣诞帽」写进角色锚点，否则脱了帽就换狗。
5. 换场景、换光线后仍要人工核对脸型、眉点、卷尾。设定稿不是 100% 锁脸开关，也不等于训练了专属模型。

---

## 4. 装扮与基础形象解耦（扩展性前提）

用户要求「做好节假日扩展的可能性」，真正的支点在这一条：

```
基础形象（裸版，永不变）
  ├─ 头饰层   hat     圣诞帽 / 南瓜帽 / 鲤鱼旗发饰 …
  ├─ 服饰层   outfit  红围巾 / 和服领 / 斗篷 …
  ├─ 特效层   fx      下雪 / 樱花 / 灯光 / 彩纸 …
  └─ UI 层    theme   accent / background / 卡片 / 图标着色
```

四层独立可组合。这样「圣诞帽 + 红围巾 + 下雪」是一组配置，而不是一张画死的图；以后做非节日装扮（雨天、成就解锁、周年）也复用同一机制。**这也是为什么设定稿必须是裸版、无配饰。**

---

## 5. 素材台账（创作留痕 · 权属举证）

> **为什么留这个**：中美司法判断 AI 生成图是否构成作品，核心都是「人有没有对最终表达施加足够控制且能否举证」。江苏「幻之翼透明艺术椅」案、桂林「大雪腌肉图」案、「猫咪吊坠图」案都因原告拿不出原始生成记录而败诉；事后按成品模拟复现，法院认定缺乏同一性，不予采信。
> **留痕即留权**：多轮提示词、每次修改的理由、参数、模型版本、生成批次、时间戳、原始输出文件，缺一项都可能成为对方攻击点。

| 编号 | 输出文件 | 本地时间 (GMT+8) | 模式 | 输入参考图 | 参数 |
| --- | --- | --- | --- | --- | --- |
| G1 | `候选方向B_扁平矢量/Professional_character_model_s_2026-11-28T07-16-47.png` | 2026-11-28 15:16 | 文生图 | 无 | 1024×1024 / high / footnote 空 / 不透明 |
| G2 | `候选方向B_扁平矢量/Using_the_uploaded_Shiba_Inu_p_2026-11-28T07-17-23.png` | 2026-11-28 15:17 | 图生图 | G1 | 1536×1024 / high / `input_fidelity=high` |
| G3 | `原始生成输出/Using_the_two_uploaded_Shiba_I_2026-11-28T07-18-54.png` | 2026-11-28 15:18 | 图生图 | `mascot_alert.jpg` + `mascot_sleeping.jpg` | 1536×1024 / high / `input_fidelity=high` |

G3 复制为正稿 `01`。G1/G2 未采用，保留仅为留痕与未来改版候选。

### G3 完整提示词（正稿）

```
Using the two uploaded Shiba Inu images as the STRICT, NON-NEGOTIABLE identity reference,
produce a professional character TURNAROUND model sheet of the EXACT SAME 3D mascot.
Do NOT redesign, do NOT restyle, do NOT simplify into flat vector art.
Four FULL-BODY views side by side in one horizontal row, all at identical scale with
head tops and paw bottoms aligned: (1) FRONT, (2) 3/4 three-quarter, (3) SIDE profile,
(4) BACK. Preserve every trait from the reference exactly: soft fluffy 3D fur render with
fine individual strands and gentle subsurface warmth; warm orange-golden fur on the top
of the head, outer ears, back, tail and legs; cream-white fluffy cheeks, muzzle, chest,
inner ears and two short pale eyebrow marks above the eyes; upright rounded triangular
ears; large glossy dark-brown round eyes with white catchlights (alert expression) OR
gently closed smiling eyes (sleepy expression); a rounded black nose and small smiling
mouth; a fluffy curled tail clearly visible in the side and back views; short rounded
paws with cream toes; chubby puppy proportions. NO collar, NO hat, NO scarf, NO clothing,
NO accessories of any kind — this is the undecorated BASE character so holiday costumes
can be layered later as separate assets. Neutral standing pose on all four paws, full body
visible from ears to paws, no cropping, no dramatic shadows on the ground. Plain soft
pale cream solid background, even soft studio lighting, no gradients or scenic elements,
clean evenly spaced layout. Only four short labels 'FRONT' '3/4' 'SIDE' 'BACK' centered
beneath each view, no other text. Absolutely NO watermark, NO border, NO frame, NO
rounded corners, NO decorative graphics.
```

### G1 完整提示词（未采用，留痕）

```
Professional character model sheet portrait: a single front-facing HEAD-AND-SHOULDERS
close-up of an original mascot character, a young Shiba Inu dog. IMMUTABLE IDENTITY
TRAITS that must remain identical in every future image: warm cream-white muzzle,
cheeks, chest and two small eyebrow spots; rich orange-tan fur on the top of the head,
ears and back; small upright triangular ears with cream inner fur; dark almond-shaped
eyes with one tiny white catchlight each; small black triangular nose; thin gentle dark
smile line; ONE distinctive small cream diamond-shaped patch in the center of the
forehead; short rounded muzzle. NO collar, NO hat, NO scarf, NO clothing, NO accessories
of any kind — this is the undecorated BASE character so that holiday costumes can be
layered on later as separate assets. Clean flat vector illustration style, crisp smooth
outlines, subtle two-tone cel shading only, NO 3D clay render, NO photorealism, NO grain
or texture noise, NO dramatic lighting. Centered, symmetrical, neutral calm friendly
expression, head and shoulders fully visible and unobstructed, plain pure white seamless
background, even studio lighting. Minimal premium app-mascot aesthetic, clear readable
silhouette at small size. Absolutely NO text, NO letters, NO labels, NO numbers, NO
watermark, NO border, NO frame, NO rounded corners.
```

> 实际输出与提示词的偏差：模型把「杏仁眼」画成闭眼弯弧，并加了额心菱形斑。这正说明**设定稿要以定稿图为准，不能以提示词为准**。

### G2 完整提示词（未采用，留痕）

```
Using the uploaded Shiba Inu portrait as the STRICT identity reference, produce a
professional character TURNAROUND model sheet of the EXACT SAME character. Four FULL-BODY
views arranged side by side in one horizontal row, all at exactly the same scale, with
head tops and paw bottoms aligned: (1) FRONT view, (2) 3/4 three-quarter view, (3) SIDE
profile view, (4) BACK view. Preserve every trait from the reference exactly: orange-tan
fur on head, ears and back; cream-white muzzle, cheeks, chest, belly, inner ears and two
eyebrow spots; ONE cream diamond patch in the center of the forehead (visible in front
and 3/4 views); small upright triangular ears; closed smiling curved eyes; small dark
brown triangular nose; thin dark smile line; a tightly curled tail clearly visible in
side and back views; short sturdy legs. NO collar, NO hat, NO scarf, NO clothing, NO
accessories of any kind. Neutral standing pose on all four paws, full body visible from
ears to paws, no cropping. Clean flat vector illustration with crisp black smooth
outlines, subtle two-tone cel shading only, NO 3D render, NO photorealism, NO dramatic
lighting, NO shadows on the ground. Plain pure white seamless background, even studio
lighting, clean evenly spaced layout. Only four short labels 'FRONT' '3/4' 'SIDE' 'BACK'
centered beneath each view, no other text. Absolutely NO watermark, NO border, NO frame,
NO rounded corners, NO decorative graphics.
```

---

## 6. AI 生成标识：本轮**没有**抹除

`01_正稿_四视图_3D毛绒.png` 右下角有平台自动添加的「AI生成 / WORKBUDDY」显式标识（图生图模式下 `footnote=""` 未生效，平台强制添加）。**本轮保留原样，不再做像素修补。**

依据《人工智能生成合成内容标识办法》（网信办等四部门，国信办通字〔2025〕2 号，2025-09-01 施行，配套强制国标 GB 45438-2025）：

- **第十条**：任何组织和个人不得恶意删除、篡改、伪造、隐匿规定的生成合成内容标识，不得为他人实施上述行为提供工具或服务。把角标裁掉、水印修掉再当成原创素材发出去，本身就踩这一条。
- **第九条**：用户主动要求提供未添加显式标识的内容时，平台可在用户协议中明确责任义务、依法留存日志（不少于六个月）后提供；**这只是把标识责任转移给用户，并未免除**。用户后续对外发布仍须主动声明并添加显式标识。
- **第七条**：互联网应用程序分发平台在上架/上线审核时，应要求开发者说明是否提供 AI 生成合成服务，并核验标识材料。

**本项目的准确定位**：App 本身**不提供**生成式 AI 功能，素材是开发阶段离线生成后内置，因此 App 不属于「生成合成服务提供者」，但 **App Store 截图、宣传视频、朋友圈物料属于「用户发布生成合成内容」**，对外发布时应主动声明。

> **流程纠偏**：上一轮为清理 App 图标初稿，我用 `cv2.inpaint` 抹掉了「AI生成 WORKBUDDY」水印。那批稿子已按用户要求整体撤回、没有进入任何包体，所以没有实际后果；但**这个做法不能沿用**。今后需要干净版本，走平台第九条的正式通道，并保留协议与日志。

---

## 7. 未采用候选

`候选方向B_扁平矢量/` 两张：干净扁平矢量风，额心菱形斑、闭眼微笑、纯白背景、无装扮、无水印。它的优点是矢量易缩放、易做分层装扮、包体小；缺点是**与现有 App 形象不是同一只狗**。

如果将来想切换：这是一次完整的形象改版，需同步替换 `mascot_*.jpg`、两段 mp4、启动屏、Watch 端资源、设定稿、AppIcon，并重做用户认知。别把它当「换个设定稿」的小事。
