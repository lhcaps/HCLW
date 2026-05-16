# W8 — Economy & Operational Safety Guide

> PR-030 交付物：经济边界、奖励幂等性、迁移清单、回滚方案、告警阈值、管理员手册。
> 前提：W7 已实现 dungeon reward tiers、corruption delta、run summary。

---

## A. Reward Economy Sanity

### A1. Reward Tier Bounds（奖励档位边界）

所有奖励定义在 `src/shared/Dungeon/DungeonDefinitions.luau` 中，使用 `RewardSet` 类型：

```lua
export type RewardSet = {
    chronicleWeight: number,   -- 声望权重（不直接加数值）
    traitMaterial: number,    -- 特质碎片（整数）
    techniqueFragment: number, -- 技术碎片（整数）
    corruptionModifier: number, -- corruption 增减量（负=减免，正=污染）
}
```

#### 规则：不许触碰 HP/Damage Inflation

**硬性不变量：**
- 奖励不得直接增加 `maxHp`、`baseDamage`、`attackPower`。
- 奖励只能改变 rule-set（move access、trait unlock、Chronicle mark、corruption band）。
- Chronicle weight 影响未来遭遇权重，不影响当前角色数值。

#### 规则：boss_reward > elite_reward > extract_reward

```lua
-- src/shared/Dungeon/DungeonDefinitions.luau 中的 benchmark（Liệt Cảnh Chuông Câm）
Silent Bell Trial:
  extraction_only.chronicleWeight = 1   -- 基准
  elite_cleared.chronicleWeight  = 3   -- 3x extraction
  boss_cleared.chronicleWeight   = 7   -- 7x extraction

  extraction_only.traitMaterial  = 0
  elite_cleared.traitMaterial   = 1
  boss_cleared.traitMaterial   = 2
```

**测试不变量：**
```lua
assert(bossCleared.chronicleWeight > eliteCleared.chronicleWeight)
assert(eliteCleared.chronicleWeight > extractOnly.chronicleWeight)
assert(bossCleared.traitMaterial >= eliteCleared.traitMaterial)
```

### A2. Reward Idempotency（幂等性检查）

`DungeonService.applyRewards()` 在内部检查 `run.rewardsGranted` 标志。
重复调用返回错误 `'rewards_already_granted'`。

**需要防止的双重应用路径：**

| 路径 | 防御 |
|------|------|
| archive callback 重复触发 | `rewardsGranted` 标志 |
| reconnect 边缘情况 | session lock 确保同一角色只处理一次 |
| boss defeat callback 重复 | `BossEncounter.onBossDefeated()` 在 phase2 → defeated 后拒绝再次调用 |
| reward resolve 重跑 | `applyRewards` 幂等；`archiveRun` 幂等 |
| 玩家快速退出重进 | run 已归档后新 run 分配新 `instanceId` |

### A3. Corruption Sink Rules（污染沉降规则）

| 事件 | Delta | 说明 |
|------|-------|------|
| 进入地牢 | +6 | 冒险代价 |
| 安全撤离（extraction） | -2 | 低风险回报 |
| 精英清除（elite clear） | -4 | 教学完成奖励 |
| Boss 清除（boss clear） | -8 | 最高风险最高回报 |

**不变量：**
- `boss_clear reduction` > `elite_clear reduction` > `extraction reduction`
- 玩家在任何单次 run 中最大 corruption 净变化 ≤ +6（只进不出）
- Nightmare band（85-100）中的 death severity 乘数加重，但不影响存档确定性

### A4. Unlock Pacing（解锁节奏）

单次 dungeon run：
- 最多解锁 1 个新 trait slot（traitMaterial 最大 2，但每 run 只解锁 1）
- Chronicle weight 累计，不直接解锁内容
- 下一级内容解锁需要 Chronicle 门槛（待 W9 定义）

---

## B. Death / Corruption / Sink Safety Review

### B1. Corruption Risk-Reward 真实性检查

Corruption 不是免费 buff：
- **Gain 条件**：进地牢、贪婪死亡、长时间高压无 purge、选择高风险路线。
- **Loss 条件**：安全撤离、精英/Boss 清除。
- **Nightmare Band（85-100）**：death severity 乘数 1.5x，但玩家仍可玩。

**Anti-exploit 规则：**
- 玩家不能通过反复进出低难度地牢刷 corruption 减免。
- 每次 run 的 corruption entry 必须≥上次 run 的 exit。
- 在同一 session 内多次触发 corruption gain 有 60 秒冷却。

### B2. Safe Extract 不成为 Farming Loop

安全撤离奖励：
```lua
-- extraction_only
chronicleWeight = 1
traitMaterial = 0
corruptionModifier = -2  -- 微量减免，不足以反复刷
```

**设计保证**：精英清除（-4）和 Boss 清除（-8）的 corruption 减免远大于 extraction（-2）。
纯 extraction 循环无法维持 Nightmare band 外的 corruption 稳定；不划算。

### B3. Death Penalty Review

- 死亡状态记录在 `PermadeathService` → `RunPlayerState.state = 'dead'`
- Chronicle entry 记录死亡次数和死亡 phase
- 死亡不影响其他玩家的 run outcome
- death severity 乘数来自 corruption band，不来自 random roll

---

## C. Migration Safety

### C1. Schema Migration Checklist（需要追踪的 schema 版本）

| Schema 文件 | 当前版本 | 追踪字段 |
|-------------|----------|----------|
| `QueueSchema.luau` | v1 | AllocationPayload, PlayerReservation, CharacterBuildSnapshot |
| `ProfileSchema.luau` | v1 | accountVersion, characters, activeCharacterId |
| `DeathSchema.luau` | v1 | DeathRecord, DeathState |
| `DungeonDefinitions.luau` | v1 | RunManifest, RunPlayerState, RunOutcome |
| `CorruptionRules.luau` | v1 | CorruptionState, CorruptionBand |

### C2. Migration Rehearsal（演练流程）

**步骤 1：Profile Schema 迁移**
```lua
-- profile migration entry point
if account.accountVersion == nil then
    account.accountVersion = 1
    account.characters = account.characters or {}
    account.characters[account.activeCharacterId] = {
        classId = account.classId or 'vanguard',
        lineageId = account.lineageId or 'human',
        traitIds = account.traitIds or {},
        corruptionValue = account.corruption or 0,
    }
end
```

**步骤 2：Run Summary 迁移**
- 旧 run summary 无 `rewardTier` 字段 → 默认 `'extraction_only'`
- 旧 run summary 无 `corruptionExit` → 默认 nil（无记录）

**步骤 3：Corruption State 迁移**
- 旧 session 无 corruption state → 默认 `value = 0, band = 'clear'`

### C3. Fallback Rules for Missing Fields

| 字段缺失 | Fallback 值 | 影响范围 |
|----------|-------------|----------|
| `accountVersion` | 1（假设最老版本） | Profile |
| `rewardTier` | `'extraction_only'` | Dungeon reward |
| `corruptionValue` | 0 | Corruption meter |
| `phase` (run) | `'warmup'` | Dungeon FSM |
| `lineageId` | `'human'` | Progression |

### C4. Rollback Checklist（回滚方案）

**触发条件：**
- Profile migration 在加载时失败 > 5% 用户
- Reward 计算产生 NaN 或负值
- Dungeon run 状态机卡在非预期 phase

**回滚步骤：**

1. **Profile Migration 回滚**
   - 将 `accountVersion` 回退至迁移前版本
   - 不删除新增字段，保留旧字段兼容
   - 设置 feature flag 禁用新 progression 功能

2. **Reward Calculation 回滚**
   - 临时硬编码 `RewardSet` 为 fallback 值（见上表）
   - 冻结 `applyRewards`，所有 run 只记录 summary 不发奖励
   - 5 分钟内心通知所有在线玩家

3. **Dungeon FSM 回滚**
   - 暂停所有新 run 的创建
   - 现有 run 标记为 `'archived'`，生成 summary
   - 玩家传送回主世界

---

## D. Operational Alerting

### D1. Alert Thresholds（告警阈值）

| 指标 | 正常范围 | Yellow 告警 | Red 告警 |
|------|----------|-------------|----------|
| `queue_ticket_expired` / min | < 5/min | 5-15/min | > 15/min |
| `orphan_reservation_cleaned` / min | < 2/min | 2-5/min | > 5/min |
| `dungeon_stale_run_cleaned` / 10min | < 3/10min | 3-8/10min | > 8/10min |
| `dungeon_run_completed.outcome=wiped` rate | < 60% | 60-80% | > 80% |
| `save_failure` / hour | = 0 | 1-3/hour | > 3/hour |
| `boss_event_coverage_gap` | = 0 | 1-2 gaps/instance | > 2 gaps/instance |
| Reward duplicate attempt / hour | = 0 | 1-3/hour | > 3/hour |

### D2. Counters to Monitor（需监控的 Counter）

通过 `TelemetryService.getMetrics()` 暴露：

```lua
-- 需要持久化的 counters（在 TelemetryService 中增加）
local persistentMetrics = {
    'queue_enqueued',
    'queue_allocated',
    'queue_handoff_confirmed',
    'queue_handoff_aborted',
    'queue_ticket_expired',
    'orphan_reservation_cleaned',
    'dungeon_run_started',
    'dungeon_elite_cleared',
    'dungeon_boss_cleared',
    'dungeon_player_death',
    'dungeon_player_extracted',
    'dungeon_player_disconnect',
    'dungeon_rewards_applied',
    'boss_defeated',
    'boss_phase_transition',
    'reward_idempotency_violation_attempt',
}
```

### D3. Admin Quick-Runbooks（快速响应手册）

#### Runbook 1：Queue 损坏

```
症状：getQueueDepth > 1000 且无 allocate
排查：
  1. 检查 getStaleTicketCount() 是否 > 80% depth
  2. 检查 orphanReservationCount 是否持续增长
  3. 检查是否有玩家反复 enqueue 同一 ticketId
操作：
  1. 调用 MatchmakingService.clearQueue(queueId) 清除积压
  2. 审查 AntiAbuseService 记录
  3. 通知受影响玩家重试
```

#### Runbook 2：Reward 重复发放

```
症状：同一 characterId 收到两次 applyRewards
排查：
  1. 检查 logs 中 reward_idempotency_violation_attempt 计数
  2. 检查是否有多服务器实例同时处理同一 characterId
操作：
  1. 标记受影响 characterId
  2. 从下一个 run 开始撤销重复 reward
  3. 如有持久化奖励，在 profile 中回滚
```

#### Runbook 3：Archive 失败

```
症状：dungeon_run_completed 但 dungeon_run_archived 未触发
排查：
  1. 检查 dungeonService.run 内存是否泄漏（runs 表持续增长）
  2. 检查 phase 是否卡在 reward_resolve
操作：
  1. 强制调用 archiveRun(instanceId) 清理
  2. 如内存泄漏：重启 server instance
  3. 记录 affected instanceIds
```

#### Runbook 4：Corruption Telemetry 异常

```
症状：corruption_gain 与 corruption_loss 差值偏离预期
排查：
  1. 检查 gain 源分布（dungeon_entry vs trait vs risk行为）
  2. 检查是否存在 anti-exploit 漏网
操作：
  1. 审查 TelemetryService.exportExchange() 查 gain 事件详情
  2. 调整 anti-spike cooldown
```

---

## E. Release Candidate Review Template

### E1. Pre-Deploy Checklist（部署前检查）

- [ ] Regression suite（`mise run test`）全部通过
- [ ] Reward tier bounds 不变量在 CI 中验证
- [ ] Migration rehearsal 在 staging 环境通过
- [ ] Rollback drill 完成并记录结果
- [ ] Alert thresholds 已配置并验证告警可达
- [ ] 所有新 schema 有版本号
- [ ] 无 `TODO` 或占位符在 W7/W8 交付物中

### E2. In-Deploy Checklist（部署中检查）

- [ ] 新 schema 字段向后兼容旧 profile
- [ ] Feature flag 关闭意外触发的 W8 内容
- [ ] 监控 dashboard 显示正常指标范围
- [ ] 第一批玩家进入 dungeon 时 telemetry 事件正确触发

### E3. Post-Deploy Checklist（部署后检查）

- [ ] 1 小时后：无 reward duplicate 告警
- [ ] 4 小时后：queue metrics 在正常范围
- [ ] 24 小时后：stale run archive 正常工作
- [ ] 72 小时后：corruption gain/loss 分布符合预期

---

## F. Test Coverage Checklist（对应 W8 规范）

| 测试项 | 覆盖文件 | 状态 |
|--------|---------|------|
| Reward tier ordering invariant | `DungeonService.spec.luau` | ✅ |
| Reward idempotency (no double grant) | `Smoke.spec.luau` | ✅ |
| Archive idempotency (no double archive) | `Smoke.spec.luau` | ✅ |
| Corruption delta correctness (entry +6, elite -4, boss -8, safe -2) | `DungeonService.spec.luau` | ✅ |
| Boss defeat idempotency | `Smoke.spec.luau` | ✅ |
| Run summary deterministic (same input → same output) | `Smoke.spec.luau` | ✅ |
| Encounter summary deterministic | `Smoke.spec.luau` | ✅ |
| Queue lifecycle dedup/allocate/cleanup | `MatchmakingService.spec.luau` | ✅ |
| Dungeon 9-phase FSM linear transition | `DungeonService.spec.luau` | ✅ |
| Boss 6-state FSM lifecycle | `BossEncounter.spec.luau` | ✅ |
| Full smoke chain (enqueue→boss clear→archive) | `Smoke.spec.luau` | ✅ |
| Failure path (death/disconnect during run) | `Smoke.spec.luau` | ✅ |
| Migration fallback rules (no crash on missing fields) | 需手动演练 | ⏳ |
| Alert threshold dry-run | 需监控接入后验证 | ⏳ |
