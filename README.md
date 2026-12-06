# DumpsterRoosters

《[浣熊模拟器 / Dumpster Gang](https://store.steampowered.com/app/2870790)》Steam Windows 版 UE4SS Lua Mod。只在原版已经有黑色公鸡的关卡，按实际参赛人数额外增加黑色公鸡；不增加普通母鸡，不改关卡任务的完成数量。

## 安装

1. 退出游戏。房主安装 [UE4SS v4.0.0](https://docs.ue4ss.com/installation-guide.html)；已有 UE4SS 时保留现有配置。
2. 把 `Mods/DumpsterRoosters`（ZIP 内的 `DumpsterRoosters` 目录）复制到房主的 UE4SS `Mods`，在现有 `mods.txt` 加一行 `DumpsterRoosters : 1`。
3. 修改 `DumpsterRoosters/scripts/config.lua` 后重启。超过原版 4 人的房间，仍由 [DumpsterMultiplayer](https://github.com/azmiao/DumpsterMutiPlayer) 创建。

## 人数规则

- 不足 6 人不增加；6–11 人加 1 只，12–16 人加 2 只，17–21 人加 3 只；此后每 5 人加 1 只，默认最多加 8 只。这里的数字**不包含原版公鸡**。
- `PlayerTiers` 格式为 `{ [最低参赛人数] = 额外公鸡数 }`。键为 2–250 的整数，值为 0–32 的整数；达到多个门槛时只用最高档，空表关闭。可删除默认循环，改成例如 `return { PlayerTiers = { [6] = 2, [12] = 4 } }`。
- 对局开始时统计一次，观战者和非活跃玩家不计；中途进出不补减。单机不增加。新增公鸡使用原版蓝图，在同一关卡的原版公鸡附近寻找可达空位；空位或 AI 控制器不足时，实际数量可能低于配置。这些新增公鸡在胜负结算时清理。
- `ROOSTERS players=… vanilla=… requested_extra=… spawned_extra=…` 记录房主侧的生成结果。原版公鸡的击倒任务不改目标数；新增公鸡能否正常计入进度仍需实测。

针对 Steam 构建 `27058657`。已从游戏资产确认农场 `Map_Farm_02` 和 `Map_Farm_02B` 有原版公鸡。多人实机尚未验证；建议先在有原版公鸡的农场关用 6 人测试，检查日志、队友是否能看到新增公鸡、公鸡是否会追击，以及结算重开后有没有重复生成。

## 开发

从仓库根目录运行 `lua tests/roosters.lua`（Lua 5.4）。GitHub Actions 在分支推送后打包，在 tag 推送后发布同一次构建的 ZIP。

[MIT 许可证](LICENSE)
