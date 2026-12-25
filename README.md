# StationRange — The Forbidden Mission

*You were never supposed to play this mission.*

**Ready or Not · Windows / Steam · v0.8.6 · UE4SS 4**  
[Downloads](https://github.com/caotaiyi/StationRange-The-Forbidden-Mission/releases) · [中文说明](#中文说明)

The station is your mission. Clear the main building, then decide whether to take your grade or risk another sweep for an S. The NPC roster can change between visits.

## What changes when you leave the firing range?

[FireLobby](https://www.nexusmods.com/readyornot/mods/6677) and [lobbyfire](https://www.nexusmods.com/readyornot/mods/8758) advertise lobby shooting. [HQ Weapons Unlocked](https://github.com/LeonGaming112/ReadyOrNot_HQWeaponsUnlocked) also covers aiming and throwables at HQ. StationRange shares the weapon unlock and adds a challenge with a finish line.

- Station NPCs react to hits and can fall. The mod tracks downed NPCs by area and gives hints for the last few in the main building.
- The main building earns 6,000 points. The exterior, rooftop and underground detention area share another 4,000 based on the fraction of optional NPCs downed. Partial progress counts.
- After the main objective, press **Y** to finish or keep playing. Completing every objective ends the run automatically.
- The game's debrief screen shows your custom score. C starts at 6,000, B at 7,000, A at 8,000, A+ at 9,000 and S at 10,000. These are unofficial mod scores.

This comparison describes the linked projects' public summaries. They are not dependencies. Disable overlapping HQ weapon mods while using StationRange.

## Install and play

1. Close the game. Install [UE4SS 4](https://github.com/UE4SS-RE/RE-UE4SS/releases) separately. The script targets Steam build 27084019. Compatibility with other builds may vary.
2. Extract the release ZIP into the active UE4SS `Mods` directory. Check for `Mods/StationRange/Scripts/main.lua` and `Mods/StationRange/enabled.txt`. If using a source archive, copy only the inner `StationRange` folder.
3. Enter HQ solo or host a private lobby with consenting players. Activation is automatic. The interface includes Chinese text.

| Key | Action |
| --- | --- |
| F7 | Log current status |
| F8 / F9 | Activate with primary / secondary |
| F10 | Suspend and attempt to restore station state |
| Y | Finish after the main objective |

Multiplayer is experimental. The host runs the challenge. Unmodded guests may see only some effects or a different debrief. Use matching versions for the full custom report. Full synchronization across separate PCs has not been verified.

To uninstall, exit the game and remove the `StationRange` folder. Leave other UE4SS mods in place.

## 中文说明

**警局陷落：禁忌任务** 把《严阵以待》的警局大厅变成一场可以评分的挑战。FireLobby 和 lobbyfire 的公开简介主打大厅开火，HQ Weapons Unlocked 还介绍了瞄准和投掷功能。StationRange 在大厅用枪之外，加入了 NPC 受击倒地、区域进度、剩余目标提示和原版结算界面。

主楼完成得 6000 分。外围、屋顶和地下拘留区合计最多再得 4000 分，按可选目标人数完成比例计分。主楼完成后按 **Y** 立即结算，也可以继续挑战。全部完成自动结算，满分为 S。分数仅用于模组挑战。

退出游戏，单独安装 UE4SS 4，将压缩包内的 StationRange 文件夹放进 UE4SS 的 Mods 目录。进入单人警局或自己主持的私人房间后自动启用。F7 查看日志，F8 / F9 使用主武器或副武器启用，F10 暂停并尝试恢复。请先禁用其他大厅解锁模组。

联机功能仍在测试。未安装的队友可能只看到部分效果，完整自定义报告建议全员使用相同版本。尚未验证跨电脑联机的全部表现。卸载时关闭游戏并移除 StationRange 文件夹即可。
