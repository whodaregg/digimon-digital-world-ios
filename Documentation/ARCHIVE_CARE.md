# 上传图集养成

v0.9.2修正新增角色的阶段资料、图鉴入口与开发测试选择。原有35条和上传844条记录沿用稳定ID，原始PNG和已有存档继续使用。

## 选择与使用

新增角色在图鉴中显示完整名称、图像与阶段。打开详情，点「使用这只数码兽开始养成」，即建立独立正式养成档案。详情关闭后回到图鉴，点「完成」返回主页。也可从「机型与规则 → 选择数码兽开始养成」搜索名称或ID。档案可喂食、训练、清洁、治疗、休息、对战、离线成长和进化，通过设备收藏切换。新增正式档案的养成记录参与跨设备图鉴收藏。经典模式下，原有COLOR角色仍按未发现剪影规则显示。

开发测试列出全部879条角色记录。选择当前COLOR规则包之外的角色时，自动建立通用养成Sandbox，保留正式来源和调试前快照。可继续修改数值、发放道具、返回主页测试、恢复快照或返回原正式设备。正式设备保持独立，测试记录不计正式收藏。

## 阶段与成长

844条角色均已匹配资料记录，其中841条有常规阶段，Burpmon与Shoutmon X2 Plus M显示等级不明，Mother D-Reaper显示无等级。Zephagamon ACE参考本体的究极体阶段。阶段不再使用统一的“待核对”占位值。

同一固定上游版本提供阶段和进化目标表，经去重、排除同阶段及逆向普通进化后，接入2495条普通进化分支。幼年期Ⅰ、幼年期Ⅱ、成长期、成熟期和完全体分别采用本游戏的60、360、1440、2160和2880分钟成长阈值。分支按训练次数选取，战斗基础数值随阶段变化。上述成长与训练条件为游戏平衡参数。同阶段与逆向目标不纳入自动成长；资料中涉及的特定机型合体前提尚需独立玩法支持。

属性、种族和必杀技尚未逐一核实，通用战斗使用未知属性与通用攻击。名称优先复用已有中文名称，其余沿用原文件名。

## 来源

角色名、阶段、目标关系和引用链接位于 `Scripts/Data/archive-metadata.json`。840条常规阶段取自与图片相同的上游固定提交。4条特殊记录补查了官方图鉴、官方卡牌和社区资料。元数据用于描述角色事实，养成数值独立配置。

[阶段及目标表](https://github.com/furudbat/wayland-vpets/blob/2b05afdaa5a2ebc306b22b4950d35bd55d62c4e0/src/embedded_assets/dmall/dmall_get_evolution_data.cpp) · [官方Burpmon](https://digimon.net/reference_en/detail.php?directory_name=burpmon) · [官方Zephagamon](https://digimon.net/reference_en/detail.php?directory_name=zephagamon) · [官方Mother D-Reaper](https://world.digimoncard.com/cards/?card_no=EX2-007&search=true) · [Shoutmon X2 Plus M](https://wikimon.net/Shoutmon_X2_Plus_M)

逐份PNG的SHA-256、尺寸、帧引用和来源保存在 `sprite-sources.json`。三种显示模式继续可选，缺失动作使用清单声明的已有帧回退。[素材权利说明](SPRITE_CREDITS.md)

## 验证

验证结果见[实测记录](VALIDATION.md)。现有v0.9.1 IPA不含本次修正。
