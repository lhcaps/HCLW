# Playable Core V1 — SPEC

## Mục tiêu

Xây một combat slice chơi được trong 7-10 ngày.
Câu hỏi lớn nhất mà prototype này trả lời: **"Combat có đã tay chưa?"**

---

## 1. Phạm vi (Scope Lock)

### 1.1 Được làm

| Hạng mục | Chi tiết |
|-----------|----------|
| Arena | 1 arena nhỏ (graybox) |
| Player controller | Local prediction, 3 action |
| Weapon | Sword (2-light chain) |
| Dummy | Auto-attack mỗi 2s, di chuyển về phía player |
| Actions | Light Attack (chain 2 hit), Parry, Dodge |
| Feedback | Hit confirm, parry confirm, stagger, miss punish |
| Movement | IDLE, WALK, SPRINT, STRAFE, JUMP, AIRBORNE, DODGE, LAND |
| Posture bar | 120 max, 18/s regen, posture break → stagger |
| Stamina bar | 100 max, 15/s regen |
| Debug HUD | F8 toggle, state, phase, parry window, dodge iframe |

### 1.2 Không làm (đóng băng)

- Dungeon, boss AI, permadeath, persistence
- Class/lineage/trait
- Heavy attack, feint, flourish
- Block
- Air dash, slide, crouch combat
- Anti-abuse phức tạp
- Rollback netcode đầy đủ

---

## 2. Kiến trúc

### 2.1 Ba tầng

```
Tầng A — Shared Grammar (CombatGrammar/init.luau)
  └── Nguồn sự thật về định nghĩa
  └── 12 combat state, 8 movement state
  └── Outcome, timing, resource config
  └── Protocol V1 types
  └── Cả client và server cùng đọc

Tầng B — Client Runtime (ClientCombatRuntime.luau)
  └── Local state machine (12 state phẳng)
  └── Input → state → animation → VFX → hitcast → send
  └── Mọi thứ xảy ra TRƯỚC KHI server phản hồi
  └── Soft reconciliation khi server resolve về

Tầng C — Server Referee (CombatRefereeService.luau)
  └── Validate: state, cooldown, range, phase
  └── Resolve: hit candidate → outcome
  └── Broadcast kết quả
  └── KHÔNG simulate feel
```

### 2.2 Protocol V1 — 3 bước

```
Client Input
    ↓
COMBAT_INTENT (attack/parry/dodge)
    ↓
Client: transition state, play animation/VFX
    ↓
[attack only] COMBAT_HIT_CANDIDATE (khi hitcast trong active frame)
    ↓
Server referee: validate gates → resolve
    ↓
COMBAT_RESOLVE → all clients
    ↓
Client: reconcile + VFX final
```

### 2.3 Validation Gates (Server)

| Gate | Mục đích |
|------|----------|
| State valid | Attacker đang ở trạng thái hợp lệ |
| Cooldown valid | Dodge rate limit |
| Range valid | Khoảng cách hợp lý |
| Phase valid | Timestamp khớp active window |
| Stamina valid | Đủ stamina |
| Invuln check | Target không ở iframe/stunned |

---

## 3. Timing Reference

### 3.1 Combat Actions

| Action | Startup | Active | Recovery | Total |
|--------|---------|--------|----------|-------|
| Sword Light 1 | 0.14s | 0.10s | 0.22s | 0.46s |
| Sword Light 2 | 0.12s | 0.10s | 0.20s | 0.42s |
| Parry | 0.08s | 0.12s | 0.15s | 0.35s |
| Perfect Parry | first 35% của active window | | | |
| Dodge | 0.05s | 0.12s iframe | 0.18s | 0.53s |

### 3.2 Resources

| Resource | Max | Regen/s | Delay |
|----------|-----|---------|-------|
| Stamina | 100 | 15 | 1.2s |
| Posture | 120 | 18 | 0.8s |

### 3.3 Posture Matrix

| Outcome | Defender Δ | Attacker Δ | Lock |
|---------|------------|------------|------|
| perfect_parried | +24% | -22% | 0.2s |
| parried | +14% | -14% | 0.15s |
| hit | -18% | 0% | 0.45s |
| stagger | -100% | 0% | 0.8s |

---

## 4. Definition of Done

**Chỉ được phép nói "V1 đã xong" khi đạt đủ 6 điều kiện này:**

| # | Điều kiện | Cách kiểm tra |
|---|------------|----------------|
| 1 | **Bấm attack → animation vào ngay, không khựng** | Test 10 lần liên tục, không có input lag rõ rệt |
| 2 | **Bấm parry có phản hồi gần như tức thì** | Parry dummy attack → KENG VFX + posture refund trong 0.1s |
| 3 | **Đánh dummy có hit confirm rõ** | Dummy flash đỏ + hitstop + screen shake xuất hiện |
| 4 | **Parry đúng nhịp → KENG/VFX/stagger ổn định** | 20 lần parry thử, ≥80% đúng thì stagger hoặc flash |
| 5 | **Dodge né được hit và có punish window rõ** | Dummy attack trong iframe window → miss confirm; sau iframe → hit confirm |
| 6 | **30-50 lượt trao đổi không kẹt state, không trừ máu sai** | Combo dummy liên tục 1 phút, kiểm tra không có: kẹt combo, kẹt recovery, máu âm, posture > max |

---

## 5. File Map

### Giữ và mở rộng

```
src/shared/CombatGrammar/init.luau      ← TẠO MỚI
src/shared/Net/RemoteRegistry.luau     ← CẬP NHẬT (V1 remotes)
src/shared/Config/CombatConfig.luau     ← Giữ nguyên
src/client/Controllers/MovementController.luau ← VIẾT LẠI
src/client/UI/Debug/CombatDebugHUD.luau ← TẠO MỚI
```

### Tạo mới

```
src/shared/CombatGrammar/init.luau
src/client/Combat/ClientCombatRuntime.luau
src/server/Combat/CombatRefereeService.luau
src/server/Combat/DummyController.luau
```

### Gác lại

```
src/server/Data/init.luau
src/server/Dungeon/init.luau
src/server/Matchmaking/init.luau
src/server/Combat/ActionGraph.luau
src/server/Combat/CombatTagService.luau
src/server/Combat/DefenseResolver.luau
src/server/Combat/FeintSystem.luau
src/server/Systems/AttackStateMachine.luau
src/server/Systems/ParryStateMachine.luau
src/server/Systems/PostureSystem.luau
src/server/Systems/StaminaSystem.luau
src/server/Movement/LocomotionStateMachine.luau
src/server/Movement/DodgeSystem.luau
src/server/Services/CombatService.luau (legacy)
src/server/Services/AntiAbuseService.luau (legacy)
src/server/Services/DisputeTraceService.luau (legacy)
src/server/Services/TelemetryService.luau (legacy)
class/lineage/trait system
corruption/permadeath
boss AI
```

---

## 6. Roadmap

### Phase 0 — Scope Lock (0.5 ngày)
- [x] Chốt bảng scope trên
- [x] Freeze mọi thứ ngoài scope

### Phase 1 — Shared Grammar (1 ngày)
- [x] `CombatGrammar/init.luau`
- [x] 12 state model, 8 movement state
- [x] Timing constants, posture matrix
- [x] Protocol V1 types

### Phase 2 — Client Runtime (2-3 ngày)
- [x] `ClientCombatRuntime.luau`
- [x] Local state machine (12 state)
- [x] Input → animation → VFX → hitcast → intent
- [x] Soft reconciliation
- [x] `CombatDebugHUD.luau`

### Phase 3 — Movement Core (1-2 ngày)
- [x] `MovementController.luau` V1
- [x] 8 state, combat-coupled
- [x] Combat lock khi attack/parry active

### Phase 4 — Server Referee (1-2 ngày)
- [x] `CombatRefereeService.luau`
- [x] Validate gates
- [x] Hit candidate → resolve
- [x] Broadcast

### Phase 5 — Dummy + Test (1 ngày)
- [x] `DummyController.luau`
- [x] Auto-attack mỗi 2s
- [x] Test 6 điều kiện Done

---

## 7. Sai lầm phải tránh

| # | Sai lầm | Đúng |
|---|---------|------|
| 1 | Vừa refactor vừa giữ full scope | Đóng băng content |
| 2 | Merge mọi thứ vào CombatController | Giữ tách biệt grammar/runtime/referee |
| 3 | Server simulate lại toàn bộ | Server chỉ referee nhẹ |
| 4 | Nhét feint/heavy/flourish/boss quá sớm | Chưa có lõi thì chưa mở rộng |
| 5 | Movement tách rời combat | Movement bị combat chi phối |

---

## 8. Sau V1 — Mở rộng tiếp

Chỉ sau khi 6 điều kiện Done đạt ≥ 5/6:

1. **Axe weapon** — thêm weapon archetype thứ 2
2. **Heavy attack / feint** — mở rộng action space
3. **Block system** — phòng thủ chủ động
4. **Boss AI move set** — từ dummy → boss thật
5. **Rollback netcode đầy đủ** — từ soft → full
6. **Persistence / Permadeath** — identity loop
