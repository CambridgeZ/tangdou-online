<template>
  <view class="page-root" :class="{ 'reduced-motion': settings.reducedMotion }">
    <!-- 顶部 Toast 提示 -->
    <view v-if="toastText" class="toast-banner cartoon-pill">
      <text class="toast-text">{{ toastText }}</text>
    </view>

    <!-- ==================== 标题 / 首页视图（未进入房间） ==================== -->
    <view v-if="!inRoom" class="home-wrap" :style="{ paddingTop: `${safeTopPx + 14}px` }">
      <view class="hero-card cartoon-card">
        <view class="hero-head">
          <image src="/static/ui/logo.png" class="hero-logo" mode="aspectFit" />
          <view class="hero-titles">
            <text class="hero-title">移糖豆大作战</text>
            <text class="hero-sub">双人实时联机 · 秘密布阵 · 策略攻击</text>
          </view>
          <view class="mini-btn btn-warm" @click="settingsOpen = true">设置</view>
        </view>

        <view class="hero-beans">
          <image
            v-for="color in COLORS"
            :key="color"
            :src="BEAN_META[color].img"
            class="hero-bean-img"
            mode="aspectFit"
          />
        </view>

        <text class="hero-desc">
          秘密排布 25 颗五色糖豆，石头剪刀布定先手，轮流选择颜色从队底踢飞补位，终局全景揭晓复盘！
        </text>
      </view>

      <!-- 最近未结束的对局恢复卡片 -->
      <view v-if="recentMatch" class="recent-card cartoon-card">
        <view class="recent-info">
          <text class="recent-title">检测到未结束的对局 · 房号 {{ recentMatch.room }}</text>
          <text class="recent-sub">
            昵称 {{ recentMatch.nickname || '糖豆玩家' }} · 阶段 {{ phaseText(recentMatch.phase) }}
          </text>
        </view>
        <view class="recent-actions">
          <view class="cartoon-btn btn-mint btn-sm" @click="resumeRecentMatch">一键返回</view>
          <view class="cartoon-btn btn-warm btn-sm" @click="dismissRecentMatch">忽略</view>
        </view>
      </view>

      <!-- 玩家昵称与联机入口 -->
      <view class="entry-card cartoon-card">
        <view class="field-group">
          <text class="field-label">你的昵称</text>
          <input
            v-model="nickname"
            class="text-input"
            maxlength="16"
            placeholder="输入昵称（最多 16 字）"
            @blur="persistNickname"
          />
        </view>

        <view class="cartoon-btn btn-gold btn-block" @click="startQuickMatch">
          ⚡ 快速开始 · 自动匹配对手
        </view>

        <view class="or-divider">
          <view class="or-line" />
          <text class="or-text">或输入房号与好友联机</text>
          <view class="or-line" />
        </view>

        <view class="room-row">
          <input
            v-model="roomInput"
            class="text-input room-input"
            maxlength="16"
            placeholder="输入 4~8 位房间码"
            @confirm="joinDirectRoom"
          />
          <view class="cartoon-btn btn-warm btn-sm" @click="fillRandomRoom">随机</view>
        </view>

        <view class="entry-actions">
          <view class="cartoon-btn btn-sky btn-half" @click="joinDirectRoom">进入房间</view>
          <view class="cartoon-btn btn-mint btn-half" @click="createAndJoinRoom">创建新房</view>
        </view>

        <view v-if="connStatus === 'connecting' || connStatus === 'reconnecting'" class="connecting-box">
          <text class="connecting-text">
            {{ connDetail || '正在连接权威联机服务器…' }}
          </text>
          <view class="mini-btn btn-soft-red" @click="cancelConnect">取消</view>
        </view>
        <text v-else-if="connDetail" class="conn-error">{{ connDetail }}</text>
      </view>

      <view class="home-footer">
        <view class="server-chip cartoon-pill" @click="settingsOpen = true">
          <text class="server-chip-text">🌐 服务器：{{ shortServerLabel }}（点此修改 IP / 域名）</text>
        </view>
        <text class="footer-link" @click="openLegal">用户协议与隐私指引</text>
      </view>
    </view>

    <!-- ==================== 联机房间视图 ==================== -->
    <view v-else class="room-wrap">
      <TopBar
        :safe-top-px="safeTopPx"
        :room-code="roomCode"
        :conn-status="connStatus"
        :phase="phase"
        :my-role="myRole"
        :both-connected="Boolean(roomState?.both_connected)"
        :voice="roomState?.voice"
        :voice-runtime="voiceRuntime"
        :call-elapsed-ms="callElapsedMs"
        @copy-room="copyRoomCode"
        @copy-invite="copyInviteLink"
        @open-settings="settingsOpen = true"
        @leave="confirmLeaveRoom"
        @voice-invite="sendVoiceInvite"
        @voice-cancel="sendVoiceCancel"
        @voice-accept="sendVoiceAccept"
        @voice-reject="sendVoiceReject"
        @voice-hangup="sendVoiceHangup"
        @voice-toggle-mute="toggleVoiceMute"
        @ptt-start="startPtt"
        @ptt-stop="stopPtt"
      />

      <!-- 语音来电与状态浮层 -->
      <VoiceOverlay
        :voice="roomState?.voice"
        :my-role="myRole"
        :caller-name="peerName"
        :voice-hint="voiceRuntime.statusMessage"
        @accept="sendVoiceAccept"
        @reject="sendVoiceReject"
      />

      <!-- 对手掉线恢复与口令接管横幅 -->
      <OfflineRecoveryBar
        :offline-recovery="roomState?.offline_recovery || null"
        :takeover-available="Boolean(roomState?.takeover_available)"
        :my-role="myRole"
        @offline-action="sendOfflineAction"
        @copy-takeover="copyTakeoverCode"
        @claim-takeover="claimTakeoverSeat"
      />

      <!-- ==================== 阶段 1：LOBBY 房间集合 ==================== -->
      <view v-if="phase === 'lobby'" class="stage-card cartoon-card">
        <view class="stage-head">
          <text class="stage-title">房间集合</text>
          <view
            v-if="isPlayer"
            class="mini-btn"
            :class="roomState?.locked ? 'btn-coral' : 'btn-warm'"
            @click="toggleRoomLock"
          >
            {{ roomState?.locked ? '🔒 已上锁（仅房号可进）' : '🔓 公开房（可快速匹配）' }}
          </view>
        </view>

        <view class="seat-grid">
          <view
            v-for="side in (['p1', 'p2'] as const)"
            :key="side"
            class="seat-card"
            :class="{
              'is-me': myRole === side,
              'is-ready': roomState?.players[side]?.lobby_ready,
              'is-empty': !roomState?.players[side]?.connected,
            }"
          >
            <view class="seat-top">
              <text class="seat-role">{{ side === 'p1' ? '玩家 1' : '玩家 2' }}</text>
              <text v-if="myRole === side" class="me-tag">我</text>
            </view>
            <text class="seat-name">
              {{
                roomState?.players[side]?.connected
                  ? roomState.players[side].name || (side === 'p1' ? '玩家1' : '玩家2')
                  : '等待玩家入座…'
              }}
            </text>
            <text v-if="roomState?.players[side]?.connected" class="seat-meta">
              {{ getPlatformDisplayName(roomState.players[side].platform) }}
            </text>
            <view
              class="seat-badge"
              :class="
                roomState?.players[side]?.lobby_ready
                  ? 'badge-ready'
                  : roomState?.players[side]?.connected
                    ? 'badge-wait'
                    : 'badge-empty'
              "
            >
              {{
                roomState?.players[side]?.lobby_ready
                  ? '已准备'
                  : roomState?.players[side]?.connected
                    ? '未准备'
                    : '空位'
              }}
            </view>
          </view>
        </view>

        <text class="stage-hint">
          {{
            roomState?.both_connected
              ? '双方已入座！点击「准备开始」即可进入秘密布阵阶段。'
              : '将房号发给好友，或保持公开状态等待快速匹配玩家加入。'
          }}
          <text v-if="(roomState?.spectators || 0) > 0">
            （当前观战 {{ roomState?.spectators }} 人）
          </text>
        </text>

        <view v-if="isPlayer" class="stage-actions">
          <view
            class="cartoon-btn btn-block"
            :class="mySeat?.lobby_ready ? 'btn-warm' : 'btn-mint'"
            @click="toggleLobbyReady"
          >
            {{ mySeat?.lobby_ready ? '取消准备' : '准备开始' }}
          </view>
        </view>
      </view>

      <!-- ==================== 阶段 2：PREP 秘密布阵 ==================== -->
      <view v-else-if="phase === 'prep'" class="stage-card cartoon-card">
        <view class="stage-head">
          <view class="head-left">
            <text class="stage-title">秘密布阵（25 颗五色糖豆）</text>
            <text class="stage-sub">
              对手状态：{{ peerSeat?.arrangement_locked ? '✅ 已锁定阵容' : '🎨 正在调整中…' }}
            </text>
          </view>
          <view
            class="timer-pill cartoon-pill"
            :class="{
              'is-paused': roomState?.prep?.timer_paused,
              'is-urgent': !roomState?.prep?.timer_paused && prepRemainingMs <= 15000,
            }"
          >
            {{ roomState?.prep?.timer_paused ? '已暂停' : formatMs(prepRemainingMs) }}
          </view>
        </view>

        <template v-if="isPlayer">
          <text class="prep-tip">
            {{
              prepLocked
                ? '你已锁定阵容，等待对手锁定后进入猜拳定先手（可解锁继续微调）。'
                : dragState.active && dragState.color
                  ? `正在拖动 #${dragState.currentIdx + 1} 号${BEAN_META[dragState.color].name}，松手即落位！`
                  : selectedPrepIdx >= 0
                    ? `已选中 #${selectedPrepIdx + 1} 号糖豆，点击任意槽位即可移动插入（再点自己取消）。`
                    : '按住任意糖豆直接拖拽即可实时挤开顺移，也支持点击两格移动；#1 为队底，#25 为队尾。'
            }}
          </text>

          <!-- 5x5 糖豆布阵网格（支持桌面鼠标 & 手机触屏实时拖拽插入） -->
          <view
            id="prep-bean-grid"
            class="bean-grid"
            :class="{ 'is-prep-draggable': !prepLocked }"
            @touchmove.stop.prevent="onPrepTouchMove"
            @touchend="onPrepTouchEnd"
            @touchcancel="onPrepTouchCancel"
          >
            <view
              v-for="(color, idx) in localQueue"
              :key="idx"
              class="prep-slot-wrap"
              @mousedown.prevent="onPrepMouseDown(idx, $event)"
              @touchstart="onPrepTouchStart(idx, $event)"
            >
              <CandySlot
                :index="idx"
                :color="color"
                :selected="!dragState.active && selectedPrepIdx === idx"
                :dragging="dragState.active && dragState.currentIdx === idx"
                :drop-target="!dragState.active && selectedPrepIdx >= 0 && selectedPrepIdx !== idx"
                @select="onPrepSlotSelect"
              />
            </view>
          </view>

          <!-- 预设排布工具栏 -->
          <view v-if="!prepLocked" class="preset-row">
            <view class="mini-btn btn-warm" @click="applyPreset('shuffle')">🎲 随机打乱</view>
            <view class="mini-btn btn-warm" @click="applyPreset('rainbow')">🌈 彩虹交替</view>
            <view class="mini-btn btn-warm" @click="applyPreset('grouped')">📦 同色分组</view>
            <view class="mini-btn btn-warm" @click="reverseArrangement">↔ 前后翻转</view>
            <view class="mini-btn btn-warm" @click="shiftArrangement(-1)">⬅ 前移一位</view>
            <view class="mini-btn btn-warm" @click="shiftArrangement(1)">➡ 后移一位</view>
          </view>

          <view class="stage-actions">
            <view
              v-if="!prepLocked"
              class="cartoon-btn btn-mint btn-block"
              @click="lockArrangement"
            >
              ✅ 锁定阵容（准备完毕）
            </view>
            <view
              v-else
              class="cartoon-btn btn-gold btn-block"
              @click="unlockArrangement"
            >
              🔓 解锁继续微调
            </view>
          </view>
        </template>

        <view v-else class="spectator-box">
          <image :src="MYSTERY_BEAN_IMG" class="mystery-icon" mode="aspectFit" />
          <text class="spectator-text">双方正在秘密排布 25 颗糖豆，阵容对观战者保密，终局全景揭晓！</text>
        </view>
      </view>

      <!-- ==================== 阶段 3：RPS 石头剪刀布定先手 ==================== -->
      <view v-else-if="phase === 'rps'" class="stage-card cartoon-card">
        <view class="stage-head">
          <view class="head-left">
            <text class="stage-title">石头剪刀布定先手 · 第 {{ roomState?.rps?.round || 1 }} 轮</text>
            <text class="stage-sub">每轮限时 10 秒，超时直接判负</text>
          </view>
          <view
            class="timer-pill cartoon-pill"
            :class="{
              'is-paused': roomState?.rps?.timer_paused,
              'is-urgent': !roomState?.rps?.timer_paused && rpsRemainingMs <= 3500,
            }"
          >
            {{ roomState?.rps?.timer_paused ? '已暂停' : formatMs(rpsRemainingMs) }}
          </view>
        </view>

        <!-- 猜拳揭晓区 -->
        <view v-if="roomState?.rps?.reveal" class="rps-reveal-box">
          <view class="rps-vs-row">
            <view class="rps-side-card">
              <text class="rps-side-name">{{ roomState.players.p1.name || '玩家1' }}</text>
              <image
                v-if="roomState.rps.reveal.choices.p1"
                :src="RPS_META[roomState.rps.reveal.choices.p1].img"
                class="rps-big-img"
                mode="aspectFit"
              />
              <text v-else class="rps-timeout-tag">超时未出</text>
              <text class="rps-choice-name">
                {{
                  roomState.rps.reveal.choices.p1
                    ? RPS_META[roomState.rps.reveal.choices.p1].name
                    : '判负'
                }}
              </text>
            </view>

            <text class="rps-vs-badge">VS</text>

            <view class="rps-side-card">
              <text class="rps-side-name">{{ roomState.players.p2.name || '玩家2' }}</text>
              <image
                v-if="roomState.rps.reveal.choices.p2"
                :src="RPS_META[roomState.rps.reveal.choices.p2].img"
                class="rps-big-img"
                mode="aspectFit"
              />
              <text v-else class="rps-timeout-tag">超时未出</text>
              <text class="rps-choice-name">
                {{
                  roomState.rps.reveal.choices.p2
                    ? RPS_META[roomState.rps.reveal.choices.p2].name
                    : '判负'
                }}
              </text>
            </view>
          </view>

          <view class="rps-result-banner">
            <text class="rps-result-text">
              {{
                roomState.rps.reveal.winner === 'tie'
                  ? '平局！即将自动重赛…'
                  : `${roomState.players[roomState.rps.reveal.winner].name || roomState.rps.reveal.winner} 赢得先手！即将开战…`
              }}
            </text>
          </view>
        </view>

        <!-- 猜拳选择区 -->
        <template v-else-if="isPlayer">
          <view class="rps-status-row">
            <text class="stage-hint">
              {{
                roomState?.rps?.your_choice
                  ? `你已选择「${RPS_META[roomState.rps.your_choice].name}」，等待对手出拳…`
                  : '请快速选择石头、剪刀或布！'
              }}
            </text>
            <text class="rps-peer-pill">
              对手：{{ peerSeat?.rps_picked ? '✅ 已出拳' : '⏳ 思考中' }}
            </text>
          </view>

          <view class="rps-choice-grid">
            <view
              v-for="choice in RPS_CHOICES"
              :key="choice"
              class="rps-card"
              :class="{
                'is-picked': roomState?.rps?.your_choice === choice,
                'is-disabled': Boolean(roomState?.rps?.your_choice) && roomState?.rps?.your_choice !== choice,
              }"
              :style="{ backgroundColor: RPS_META[choice].bg }"
              @click="pickRps(choice)"
            >
              <image :src="RPS_META[choice].img" class="rps-img" mode="aspectFit" />
              <text class="rps-label">{{ RPS_META[choice].name }}</text>
            </view>
          </view>
        </template>

        <view v-else class="spectator-box">
          <text class="spectator-text">两位玩家正在石头剪刀布决定先手，请稍候…</text>
        </view>
      </view>

      <!-- ==================== 阶段 4：BATTLE 攻击阶段 ==================== -->
      <view v-else-if="phase === 'battle'" class="battle-wrap">
        <!-- 顶部回合与倒计时卡片 -->
        <view
          class="turn-card cartoon-card"
          :class="{
            'turn-mine': isMyTurn,
            'turn-urgent': !roomState?.battle?.turn_timer_paused && battleRemainingMs <= 5000,
          }"
        >
          <view class="turn-left">
            <text class="turn-title">
              第 {{ roomState?.battle?.turn_number || 1 }} 回合 ·
              {{
                isPlayer
                  ? isMyTurn
                    ? '轮到你选择颜色攻击！'
                    : `等待 ${peerName} 出招…`
                  : `轮到 ${currentTurnName} 出招`
              }}
            </text>
            <text class="turn-sub">
              从对手队底扫描首颗同色糖豆，连同其前方一并踢飞；结果在终局前完全保密！
            </text>
          </view>
          <view
            class="timer-pill cartoon-pill"
            :class="{
              'is-paused': roomState?.battle?.turn_timer_paused,
              'is-urgent': !roomState?.battle?.turn_timer_paused && battleRemainingMs <= 5000,
            }"
          >
            {{ roomState?.battle?.turn_timer_paused ? '已暂停' : formatMs(battleRemainingMs) }}
          </view>
        </view>

        <!-- 出招色板（玩家可见，先选色再点击确认） -->
        <view v-if="isPlayer" class="attack-card cartoon-card">
          <view class="section-head">
            <text class="section-title">选择颜色攻击</text>
            <text class="section-meta">
              {{
                !isMyTurn
                  ? '对手思考中，暂不可选'
                  : selectedAttackColor
                    ? `已选「${BEAN_META[selectedAttackColor].name}」，点击下方按钮确认出招`
                    : '先点击一种颜色，再点击确认出招'
              }}
            </text>
          </view>
          <view class="color-picker-row">
            <view
              v-for="color in COLORS"
              :key="color"
              class="color-btn"
              :class="{
                'is-selected': selectedAttackColor === color,
                'is-disabled': !isMyTurn || !roomState?.both_connected,
              }"
              :style="{
                backgroundColor: BEAN_META[color].bg,
                borderColor: selectedAttackColor === color ? '#3c2618' : BEAN_META[color].color,
              }"
              @click="selectAttackColor(color)"
            >
              <text v-if="selectedAttackColor === color" class="color-picked-badge">✓</text>
              <image :src="BEAN_META[color].img" class="color-btn-img" mode="aspectFit" />
              <text class="color-btn-name" :style="{ color: BEAN_META[color].text }">
                {{ BEAN_META[color].name }}
              </text>
            </view>
          </view>
          <view
            class="cartoon-btn btn-block attack-confirm-btn"
            :class="
              isMyTurn && roomState?.both_connected && selectedAttackColor
                ? 'btn-mint'
                : 'btn-warm is-disabled'
            "
            @click="confirmAttack"
          >
            {{
              !isMyTurn
                ? '等待对手出招…'
                : selectedAttackColor
                  ? `确认选择：${BEAN_META[selectedAttackColor].name}`
                  : '先点击选色'
            }}
          </view>
        </view>

        <!-- 己方糖豆队列实况（玩家可见） -->
        <view v-if="isPlayer && roomState?.battle" class="queue-card cartoon-card">
          <view class="section-head">
            <text class="section-title">
              你的剩余糖豆（{{ roomState.battle.your_remaining }} / 25）
            </text>
            <text class="section-meta">剩余为 0 即落败</text>
          </view>

          <!-- 最近一次受击播报 -->
          <view v-if="latestIncoming" class="incoming-alert" :class="latestIncoming.hit ? 'alert-hit' : 'alert-miss'">
            <text class="incoming-alert-text">
              <template v-if="latestIncoming.timed_out">
                第 {{ latestIncoming.turn }} 回合：对手超时跳过，你的队列安然无恙！
              </template>
              <template v-else-if="latestIncoming.hit">
                第 {{ latestIncoming.turn }} 回合：被踢飞 {{ latestIncoming.removed_count }} 颗（
                {{ latestIncoming.removed_beans.map(c => BEAN_META[c].short).join('、') }}
                ），还剩 {{ latestIncoming.remaining_count }} 颗！
              </template>
              <template v-else>
                第 {{ latestIncoming.turn }} 回合：对手选色未命中，你的队列毫发无伤！
              </template>
            </text>
          </view>

          <view class="bean-grid">
            <CandySlot
              v-for="idx in QUEUE_LENGTH"
              :key="idx"
              :index="idx - 1"
              :color="roomState.battle.your_queue[idx - 1] || ''"
              compact
            />
          </view>
        </view>

        <!-- 战况记录（我的出招 / 受击明细） -->
        <view v-if="isPlayer && roomState?.battle" class="log-card cartoon-card">
          <view class="tab-row">
            <view
              class="tab-pill"
              :class="battleLogTab === 'attacks' ? 'btn-gold' : 'btn-warm'"
              @click="battleLogTab = 'attacks'"
            >
              我的出招（{{ roomState.battle.your_attacks.length }}）
            </view>
            <view
              class="tab-pill"
              :class="battleLogTab === 'incoming' ? 'btn-gold' : 'btn-warm'"
              @click="battleLogTab = 'incoming'"
            >
              受击记录（{{ roomState.battle.your_incoming.length }}）
            </view>
          </view>

          <view v-if="battleLogTab === 'attacks'" class="log-list">
            <text v-if="roomState.battle.your_attacks.length === 0" class="log-empty">
              暂无出招记录
            </text>
            <view
              v-for="item in reversedAttacks"
              :key="item.turn"
              class="log-item"
            >
              <text class="log-turn">第 {{ item.turn }} 回合</text>
              <text class="log-detail">
                {{
                  item.timed_out
                    ? '超时自动跳过'
                    : `选择了 ${item.color ? BEAN_META[item.color].name : '未知'}（效果终局揭晓）`
                }}
              </text>
            </view>
          </view>

          <view v-else class="log-list">
            <text v-if="roomState.battle.your_incoming.length === 0" class="log-empty">
              暂未受到攻击
            </text>
            <view
              v-for="item in reversedIncoming"
              :key="item.turn"
              class="log-item"
            >
              <text class="log-turn">第 {{ item.turn }} 回合</text>
              <text class="log-detail">
                {{
                  item.timed_out
                    ? '对手超时跳过'
                    : item.hit
                      ? `被踢飞 ${item.removed_count} 颗（${item.removed_beans.map(c => BEAN_META[c].short).join('')}），剩 ${item.remaining_count} 颗`
                      : '对手未命中'
                }}
              </text>
            </view>
          </view>
        </view>

        <!-- 观战视图 -->
        <view v-if="!isPlayer" class="stage-card cartoon-card spectator-box">
          <image :src="MYSTERY_BEAN_IMG" class="mystery-icon" mode="aspectFit" />
          <text class="spectator-text">
            对局攻击进行中（已进行 {{ roomState?.battle?.turn_timeline?.length || 0 }} 回合），终局将完整公开双方队列与逐回合复盘！
          </text>
        </view>
      </view>

      <!-- ==================== 阶段 5：FINISHED 终局揭晓与复盘 ==================== -->
      <view v-else-if="phase === 'finished' && roomState?.reveal" class="reveal-wrap">
        <!-- 胜负横幅 -->
        <view
          class="winner-card cartoon-card"
          :class="
            myRole === roomState.reveal.winner
              ? 'banner-win'
              : isPlayer
                ? 'banner-lose'
                : 'banner-neutral'
          "
        >
          <text class="winner-title">
            {{
              myRole === roomState.reveal.winner
                ? '🎉 恭喜你赢得本局胜利！'
                : isPlayer
                  ? '🍬 本局惜败，再来一盘翻盘！'
                  : `🏆 ${roomState.players[roomState.reveal.winner].name || roomState.reveal.winner} 获胜！`
            }}
          </text>
          <text class="winner-sub">
            {{
              roomState.reveal.finish_reason === 'opponent_disconnect'
                ? '对手掉线超时判胜 · '
                : '率先清空对手 25 颗糖豆 · '
            }}
            共 {{ roomState.reveal.stats.total_turns }} 回合 · 先手：
            {{ roomState.players[roomState.reveal.first_turn].name || roomState.reveal.first_turn }}
          </text>

          <!-- 再来一局按钮 -->
          <view v-if="isPlayer" class="rematch-row">
            <view
              class="cartoon-btn btn-sm"
              :class="mySeat?.rematch_ready ? 'btn-warm' : 'btn-mint'"
              @click="toggleRematch"
            >
              {{ mySeat?.rematch_ready ? '取消再来一局' : '🔥 再来一局' }}
            </view>
            <text class="rematch-hint">
              对手：{{ peerSeat?.rematch_ready ? '✅ 已同意再来一局' : '等待确认' }}
            </text>
          </view>
        </view>

        <!-- 双方统计对比 -->
        <view class="stats-grid">
          <view v-for="side in (['p1', 'p2'] as const)" :key="side" class="stat-card cartoon-card">
            <text class="stat-name">
              {{ roomState.players[side].name || (side === 'p1' ? '玩家1' : '玩家2') }}
              <text v-if="roomState.reveal.winner === side">👑</text>
            </text>
            <text class="stat-line">
              命中 {{ roomState.reveal.stats[side].hits }} / 出招 {{ roomState.reveal.stats[side].attacks }}
            </text>
            <text class="stat-line">
              总踢出 {{ roomState.reveal.stats[side].total_kicked }} 颗 · 单次最高 {{ roomState.reveal.stats[side].max_kick }} 颗
            </text>
            <text class="stat-line">终局剩余 {{ roomState.reveal.stats[side].remaining }} 颗</text>
          </view>
        </view>

        <!-- 全景逐回合复盘播放器 -->
        <view class="replay-card cartoon-card">
          <view class="section-head">
            <text class="section-title">
              全景复盘（步骤 {{ replayStep }} / {{ roomState.reveal.battle_log.length }}）
            </text>
            <text class="section-meta">{{ settings.replaySpeed }}x 速度</text>
          </view>

          <view class="replay-controls">
            <view class="mini-btn btn-warm" @click="replayStep = 0; stopReplay()">重置</view>
            <view class="mini-btn btn-warm" @click="stepReplay(-1)">上一步</view>
            <view
              class="mini-btn"
              :class="replayPlaying ? 'btn-coral' : 'btn-mint'"
              @click="toggleReplayPlay"
            >
              {{ replayPlaying ? '暂停' : '自动播放' }}
            </view>
            <view class="mini-btn btn-warm" @click="stepReplay(1)">下一步</view>
            <view class="mini-btn btn-sky" @click="jumpReplayEnd">终局</view>
          </view>

          <!-- 当前步骤解说 -->
          <view class="replay-desc-box">
            <text v-if="!currentReplayEntry" class="replay-desc-text">
              开局初始阵容：双方秘密排布的 25 颗糖豆完整亮相！
            </text>
            <text v-else class="replay-desc-text">
              第 {{ currentReplayEntry.turn }} 回合 ·
              {{ roomState.players[currentReplayEntry.attacker].name || currentReplayEntry.attacker }}
              <template v-if="currentReplayEntry.timed_out">超时跳过。</template>
              <template v-else>
                选择「{{ currentReplayEntry.color ? BEAN_META[currentReplayEntry.color].name : '' }}」攻击
                {{ roomState.players[currentReplayEntry.target].name || currentReplayEntry.target }}：
                {{
                  currentReplayEntry.hit
                    ? `命中 #${currentReplayEntry.hit_index + 1}，踢飞 ${currentReplayEntry.kicked_count} 颗！剩余 ${currentReplayEntry.target_remaining} 颗`
                    : '未命中！'
                }}
              </template>
            </text>
          </view>

          <!-- 双方实时复盘队列 -->
          <view
            v-for="side in (['p1', 'p2'] as const)"
            :key="side"
            class="replay-board"
          >
            <view class="section-head">
              <text class="board-title">
                {{ roomState.players[side].name || (side === 'p1' ? '玩家1' : '玩家2') }}
                的队列（剩 {{ replaySnapshot[side].length }} 颗）
              </text>
            </view>
            <view class="bean-grid">
              <CandySlot
                v-for="idx in QUEUE_LENGTH"
                :key="idx"
                :index="idx - 1"
                :color="replaySnapshot[side][idx - 1] || ''"
                :kick-highlight="isReplayKickSlot(side, idx - 1)"
                compact
              />
            </view>
          </view>
        </view>
      </view>
    </view>

    <!-- 隐私保护首次弹窗 -->
    <PrivacyModal
      :visible="privacyVisible"
      @agree="onPrivacyAgree"
      @disagree="onPrivacyDisagree"
    />

    <!-- 拖拽时顶层浮起的糖豆卡（Ghost Card，跟随手指/鼠标并带倾斜动画） -->
    <view
      v-if="dragState.active && dragState.color"
      class="drag-ghost-card"
      :style="dragGhostStyle"
    >
      <view class="ghost-head">
        <text class="ghost-num">#{{ dragState.currentIdx + 1 }}</text>
        <text v-if="dragState.currentIdx === 0" class="ghost-tag tag-bottom">队底</text>
        <text v-else-if="dragState.currentIdx === 24" class="ghost-tag tag-tail">队尾</text>
      </view>
      <image :src="BEAN_META[dragState.color].img" class="ghost-img" mode="aspectFit" />
      <text class="ghost-name" :style="{ color: BEAN_META[dragState.color].text }">
        {{ BEAN_META[dragState.color].short }}
      </text>
    </view>

    <!-- 设置弹窗 -->
    <SettingsModal
      :visible="settingsOpen"
      :settings="settings"
      :server-url="activeServerUrl"
      @close="settingsOpen = false"
      @update-settings="onUpdateSettings"
      @update-server="onUpdateServer"
    />
  </view>
</template>

<script setup lang="ts">
import { onLoad, onShareAppMessage, onUnload } from '@dcloudio/uni-app';
import { computed, reactive, ref } from 'vue';
import CandySlot from '../../components/CandySlot.vue';
import OfflineRecoveryBar from '../../components/OfflineRecoveryBar.vue';
import PrivacyModal from '../../components/PrivacyModal.vue';
import SettingsModal from '../../components/SettingsModal.vue';
import TopBar from '../../components/TopBar.vue';
import VoiceOverlay from '../../components/VoiceOverlay.vue';
import { audioManager } from '../../core/audio';
import { getDefaultWsUrl, getPlatformDisplayName, normalizeWsUrl } from '../../core/config';
import { GameConnection, type ConnectionStatus } from '../../core/connection';
import {
  applyKickFromBottom,
  COLORS,
  describeErrorCode,
  generateRandomRoomCode,
  isValidArrangement,
  isValidRoomCode,
  makePresetArrangement,
  moveBeanInsert,
  otherSeat,
  QUEUE_LENGTH,
  RPS_CHOICES,
  sanitizeRoomCode,
  type BattleLogEntry,
  type BeanColor,
  type GamePhase,
  type PlayerRole,
  type RpsChoice,
  type SeatSide,
  type StatePacket,
  type WelcomePacket,
} from '../../core/protocol';
import {
  clearRecentMatch,
  clearResumeRecord,
  loadCustomServer,
  loadNickname,
  loadPrivacyAccepted,
  loadRecentMatch,
  loadResumeToken,
  loadSettings,
  saveCustomServer,
  saveNickname,
  savePrivacyAccepted,
  saveResumeRecord,
  saveSettings,
  type ResumeRecord,
  type UserSettings,
} from '../../core/storage';
import { BEAN_META, formatMs, MYSTERY_BEAN_IMG, RPS_META } from '../../core/theme';
import { VoiceController, type VoiceRuntimeSnapshot } from '../../core/voice';

// 安全区顶部高度
const safeTopPx = ref(8);
try {
  const sys = uni.getSystemInfoSync();
  safeTopPx.value = Math.max(8, Number(sys?.statusBarHeight || 0) + 6);
} catch {}

// 用户配置与本地状态
const settings = ref<UserSettings>(loadSettings());
audioManager.applySettings(settings.value.muted, settings.value.bgmMuted);

const customServer = ref<string>(loadCustomServer());
const activeServerUrl = computed(() => customServer.value || getDefaultWsUrl());
const shortServerLabel = computed(() =>
  activeServerUrl.value.replace(/^wss?:\/\//, '').replace(/\/ws$/, ''),
);

const nickname = ref<string>(loadNickname() || '糖豆玩家');
const roomInput = ref<string>('');
const recentMatch = ref<ResumeRecord | null>(loadRecentMatch());
const privacyVisible = ref<boolean>(!loadPrivacyAccepted());
const settingsOpen = ref<boolean>(false);
const pendingInviteRoom = ref<string>('');

// Toast 提示
const toastText = ref('');
let toastTimer: ReturnType<typeof setTimeout> | null = null;
function showToast(msg: string, duration = 2600) {
  toastText.value = msg;
  if (toastTimer) clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    toastText.value = '';
    toastTimer = null;
  }, duration);
}

// 联机状态
const connStatus = ref<ConnectionStatus>('idle');
const connDetail = ref<string>('');
const roomCode = ref<string>('');
const myRole = ref<PlayerRole>('spectator');
const resumeToken = ref<string>('');
const roomState = ref<StatePacket | null>(null);
const inRoom = computed(() => Boolean(roomCode.value && roomState.value));
const phase = computed<GamePhase>(() => roomState.value?.phase || 'lobby');
const isPlayer = computed(() => myRole.value === 'p1' || myRole.value === 'p2');
const peerSide = computed<SeatSide>(() => (myRole.value === 'p1' ? 'p2' : 'p1'));
const mySeat = computed(() =>
  isPlayer.value && roomState.value ? roomState.value.players[myRole.value as SeatSide] : null,
);
const peerSeat = computed(() =>
  isPlayer.value && roomState.value ? roomState.value.players[peerSide.value] : null,
);
const peerName = computed(() => peerSeat.value?.name || (peerSide.value === 'p1' ? '玩家1' : '玩家2'));

// 计时器平滑刷新基准
const stateReceivedAt = ref<number>(Date.now());
const nowTick = ref<number>(Date.now());
const elapsedSinceState = computed(() => Math.max(0, nowTick.value - stateReceivedAt.value));

const prepRemainingMs = computed(() => {
  const prep = roomState.value?.prep;
  if (!prep) return 0;
  return prep.timer_paused ? prep.remaining_ms : Math.max(0, prep.remaining_ms - elapsedSinceState.value);
});

const rpsRemainingMs = computed(() => {
  const rps = roomState.value?.rps;
  if (!rps) return 0;
  return rps.timer_paused ? rps.remaining_ms : Math.max(0, rps.remaining_ms - elapsedSinceState.value);
});

const battleRemainingMs = computed(() => {
  const b = roomState.value?.battle;
  if (!b) return 0;
  return b.turn_timer_paused
    ? b.turn_remaining_ms
    : Math.max(0, b.turn_remaining_ms - elapsedSinceState.value);
});

const callElapsedMs = computed(() => {
  const voice = roomState.value?.voice;
  if (!voice || voice.status !== 'active') return 0;
  return voice.reconnecting
    ? voice.connected_ms
    : Math.max(0, (voice.connected_ms || 0) + elapsedSinceState.value);
});

// 布阵本地状态
const localQueue = ref<BeanColor[]>(makePresetArrangement('shuffle'));
const selectedPrepIdx = ref<number>(-1);
const prepLocked = computed(() => Boolean(roomState.value?.prep?.your_locked));

// Godot 风格实时拖拽插入重排状态
interface GridRect {
  left: number;
  top: number;
  width: number;
  height: number;
}
const dragState = reactive<{
  pressing: boolean;
  active: boolean;
  isTouch: boolean;
  originIdx: number;
  currentIdx: number;
  color: BeanColor | '';
  startX: number;
  startY: number;
  x: number;
  y: number;
  prevX: number;
  tiltDeg: number;
  cellW: number;
  cellH: number;
}>({
  pressing: false,
  active: false,
  isTouch: false,
  originIdx: -1,
  currentIdx: -1,
  color: '',
  startX: 0,
  startY: 0,
  x: 0,
  y: 0,
  prevX: 0,
  tiltDeg: 0,
  cellW: 72,
  cellH: 72,
});
let dragStartQueue: BeanColor[] = [];
let dragGridRect: GridRect | null = null;
let lastShiftSfxAt = 0;
let suppressNextClickUntil = 0;

const dragGhostStyle = computed(() => {
  const meta = dragState.color ? BEAN_META[dragState.color] : null;
  const tilt = settings.value.reducedMotion ? 0 : dragState.tiltDeg;
  return {
    left: `${dragState.x}px`,
    top: `${dragState.y}px`,
    width: `${Math.max(58, Math.min(118, dragState.cellW))}px`,
    height: `${Math.max(66, Math.min(96, dragState.cellH))}px`,
    backgroundColor: meta?.bg || '#fffdf8',
    borderColor: '#ff6b57',
    transform: `translate(-50%, -58%) scale(1.08) rotate(${tilt.toFixed(1)}deg)`,
  };
});

// 对战本地状态
const battleLogTab = ref<'attacks' | 'incoming'>('attacks');
const selectedAttackColor = ref<BeanColor | ''>('');
const isMyTurn = computed(
  () => isPlayer.value && roomState.value?.battle?.current_turn === myRole.value,
);
const currentTurnName = computed(() => {
  const side = roomState.value?.battle?.current_turn;
  if (!side || !roomState.value) return '';
  return roomState.value.players[side]?.name || (side === 'p1' ? '玩家1' : '玩家2');
});
const latestIncoming = computed(() => {
  const list = roomState.value?.battle?.your_incoming || [];
  return list.length > 0 ? list[list.length - 1] : null;
});
const reversedAttacks = computed(() =>
  (roomState.value?.battle?.your_attacks || []).slice().reverse(),
);
const reversedIncoming = computed(() =>
  (roomState.value?.battle?.your_incoming || []).slice().reverse(),
);

// 终局复盘状态
const replayStep = ref<number>(0);
const replayPlaying = ref<boolean>(false);
let replayTimer: ReturnType<typeof setTimeout> | null = null;

const currentReplayEntry = computed<BattleLogEntry | null>(() => {
  const log = roomState.value?.reveal?.battle_log || [];
  if (replayStep.value <= 0 || replayStep.value > log.length) return null;
  return log[replayStep.value - 1];
});

const replaySnapshot = computed<{ p1: BeanColor[]; p2: BeanColor[] }>(() => {
  const reveal = roomState.value?.reveal;
  if (!reveal) return { p1: [], p2: [] };
  const queues: { p1: BeanColor[]; p2: BeanColor[] } = {
    p1: reveal.initial_queues.p1.slice(),
    p2: reveal.initial_queues.p2.slice(),
  };
  const limit = Math.min(replayStep.value, reveal.battle_log.length);
  for (let i = 0; i < limit; i += 1) {
    const entry = reveal.battle_log[i];
    if (!entry.timed_out && entry.color) {
      const res = applyKickFromBottom(queues[entry.target], entry.color);
      queues[entry.target] = res.remaining;
    }
  }
  return queues;
});

function isReplayKickSlot(side: SeatSide, index: number): boolean {
  const entry = currentReplayEntry.value;
  if (!entry || entry.timed_out || !entry.hit || entry.target !== side) return false;
  return index === 0 && replaySnapshot.value[side].length > 0 && entry.kicked_count > 0;
}

// 语音控制器与实时状态
const voiceRuntime = reactive<VoiceRuntimeSnapshot>({
  transport: 'none',
  rtcState: 'idle',
  localMuted: false,
  localSpeaking: false,
  remoteSpeaking: false,
  recordingClip: false,
  statusMessage: '',
});

let lastEventSeq = 0;
let lastPhase: GamePhase | '' = '';

const connection = new GameConnection({
  onStatus(status, detail) {
    connStatus.value = status;
    connDetail.value = detail || '';
    if (status === 'offline' && detail) {
      showToast(detail, 3500);
    }
  },
  onWelcome(packet: WelcomePacket) {
    roomCode.value = packet.room;
    myRole.value = packet.role;
    resumeToken.value = packet.resume_token || '';
    lastEventSeq = 0;
    if (packet.role !== 'spectator' && packet.resume_token) {
      saveResumeRecord({
        room: packet.room,
        server: activeServerUrl.value,
        token: packet.resume_token,
        role: packet.role,
        nickname: nickname.value.trim() || '糖豆玩家',
        phase: 'lobby',
      });
      recentMatch.value = loadRecentMatch();
    }
    if (packet.join_mode === 'quick_matched') {
      showToast(`已为你自动匹配进入房间 ${packet.room}！`);
    } else if (packet.join_mode === 'quick_created') {
      showToast(`已创建公开房 ${packet.room}，等待对手匹配加入…`);
    }
  },
  onState(packet: StatePacket) {
    const prevPhase = lastPhase;
    roomState.value = packet;
    stateReceivedAt.value = Date.now();
    nowTick.value = Date.now();

    // 更新本地布阵队列
    if (packet.phase === 'prep' && packet.prep && isValidArrangement(packet.prep.your_queue)) {
      if (prevPhase !== 'prep' || packet.prep.your_locked) {
        if (dragState.pressing || dragState.active) {
          cancelPrepDrag(false);
        }
        localQueue.value = packet.prep.your_queue.slice();
        selectedPrepIdx.value = -1;
      }
    } else if (dragState.pressing || dragState.active) {
      cancelPrepDrag(false);
    }

    // 进入终局初始化复盘
    if (packet.phase === 'finished' && prevPhase !== 'finished') {
      stopReplay();
      replayStep.value = 0;
      if (packet.reveal && isPlayer.value) {
        audioManager.play(packet.reveal.winner === myRole.value ? 'victory' : 'defeat');
      }
      clearResumeRecord(activeServerUrl.value, packet.room);
      recentMatch.value = loadRecentMatch();
    } else if (isPlayer.value && resumeToken.value) {
      saveResumeRecord({
        room: packet.room,
        server: activeServerUrl.value,
        token: resumeToken.value,
        role: myRole.value,
        nickname: nickname.value.trim() || '糖豆玩家',
        phase: packet.phase,
      });
      recentMatch.value = loadRecentMatch();
    }

    // 根据事件播放音效与提示
    if (packet.event && packet.event.seq > lastEventSeq) {
      lastEventSeq = packet.event.seq;
      handleRoomEvent(packet.event.kind, packet.event.actor);
    }

    // 回合切换或离开 battle 时清空已选颜色
    if (packet.phase !== 'battle' || packet.battle?.current_turn !== myRole.value) {
      selectedAttackColor.value = '';
    }

    lastPhase = packet.phase;

    // 同步语音状态
    voiceController.syncServerVoice(packet.voice, myRole.value, peerName.value);
  },
  onVoiceSignal(packet) {
    void voiceController.handleSignal(packet);
  },
  onVoiceClip(packet) {
    voiceController.handleIncomingClip(packet);
  },
  onErrorPacket(packet) {
    audioManager.play('cancel');
    showToast(describeErrorCode(packet.code), 3000);
  },
  onResumedElsewhere() {
    voiceController.stop();
  },
});

const voiceController = new VoiceController({
  sendWs: payload => connection.send(payload),
  getHttpOrigin: () => connection.getHttpOrigin(),
  getIceServers: () => connection.getIceServers(),
  getRoomCode: () => roomCode.value,
  getMyRole: () => myRole.value,
  getResumeToken: () => resumeToken.value,
  onRuntimeChange: snap => {
    Object.assign(voiceRuntime, snap);
  },
  onToast: msg => showToast(msg),
});

function handleRoomEvent(kind: string, actor: string) {
  switch (kind) {
    case 'lobby_ready':
    case 'arrangement_locked':
      audioManager.play('lock_confirm');
      break;
    case 'rps_decided':
    case 'rps_tie':
      audioManager.play('rps_reveal');
      break;
    case 'attack_submitted':
      if (actor === myRole.value) {
        audioManager.play('mystery_launch');
      } else {
        const inc = latestIncoming.value;
        audioManager.play(inc?.hit ? 'kick_burst' : 'bean_pop');
      }
      break;
    case 'voice_invite':
      if (actor !== myRole.value) {
        audioManager.play('ring');
      }
      break;
    case 'room_locked':
      showToast('房间已上锁，不再接受快速匹配');
      break;
    case 'room_unlocked':
      showToast('房间已解锁，允许快速匹配进入');
      break;
    default:
      break;
  }
}

// 定时器：每秒平滑刷新 5 次
const clockTimer = setInterval(() => {
  if (inRoom.value) {
    nowTick.value = Date.now();
  }
}, 200);

// 页面生命周期
onLoad(query => {
  const rawRoom = typeof query?.room === 'string' ? sanitizeRoomCode(query.room) : '';
  if (rawRoom && isValidRoomCode(rawRoom)) {
    roomInput.value = rawRoom;
    if (!privacyVisible.value) {
      connectDirect(rawRoom);
    } else {
      pendingInviteRoom.value = rawRoom;
    }
  }
});

onShareAppMessage(() => {
  const code = roomCode.value || sanitizeRoomCode(roomInput.value);
  return {
    title: code
      ? `快来《移糖豆大作战》房间 ${code} 和我一决高下！`
      : '《移糖豆大作战》双人实时联机策略桌游，来一局！',
    path: code ? `/pages/index/index?room=${code}` : '/pages/index/index',
  };
});

onUnload(() => {
  clearInterval(clockTimer);
  stopReplay();
  unbindWindowDragListeners();
  if (toastTimer) clearTimeout(toastTimer);
  voiceController.stop();
  connection.disconnect(true);
  audioManager.destroy();
});

// ==================== 隐私与设置交互 ====================
function onPrivacyAgree() {
  savePrivacyAccepted(true);
  privacyVisible.value = false;
  audioManager.unlock();
  if (pendingInviteRoom.value) {
    const code = pendingInviteRoom.value;
    pendingInviteRoom.value = '';
    connectDirect(code);
  }
}

function onPrivacyDisagree() {
  showToast('请先同意隐私保护指引后再开始联机游戏');
}

function onUpdateSettings(next: UserSettings) {
  settings.value = next;
  saveSettings(next);
  audioManager.applySettings(next.muted, next.bgmMuted);
}

function onUpdateServer(url: string) {
  const normalized = url ? normalizeWsUrl(url) : '';
  customServer.value = normalized;
  saveCustomServer(normalized);
}

function openLegal() {
  uni.navigateTo({ url: '/pages/legal/index' });
}

function persistNickname() {
  const clean = nickname.value.trim().slice(0, 16) || '糖豆玩家';
  nickname.value = clean;
  saveNickname(clean);
}

// ==================== 首页连接操作 ====================
function ensureReadyToConnect(): boolean {
  if (privacyVisible.value) {
    showToast('请先同意隐私保护指引');
    return false;
  }
  audioManager.unlock();
  persistNickname();
  return true;
}

function startQuickMatch() {
  if (!ensureReadyToConnect()) return;
  audioManager.play('bean_pop');
  connection.connect({
    serverUrl: activeServerUrl.value,
    mode: 'quick',
    nickname: nickname.value,
  });
}

function fillRandomRoom() {
  audioManager.play('bean_pop');
  roomInput.value = generateRandomRoomCode();
}

function createAndJoinRoom() {
  if (!ensureReadyToConnect()) return;
  const code = generateRandomRoomCode();
  roomInput.value = code;
  connectDirect(code);
}

function joinDirectRoom() {
  if (!ensureReadyToConnect()) return;
  const code = sanitizeRoomCode(roomInput.value);
  if (!isValidRoomCode(code)) {
    audioManager.play('cancel');
    showToast('请输入 4~8 位字母或数字房间码');
    return;
  }
  roomInput.value = code;
  connectDirect(code);
}

function connectDirect(code: string, explicitToken?: string, takeoverCode?: string) {
  audioManager.play('bean_pop');
  const savedToken = explicitToken ?? loadResumeToken(activeServerUrl.value, code);
  connection.connect({
    serverUrl: activeServerUrl.value,
    mode: 'direct',
    roomCode: code,
    nickname: nickname.value,
    resumeToken: savedToken || undefined,
    takeoverCode,
  });
}

function resumeRecentMatch() {
  if (!recentMatch.value || !ensureReadyToConnect()) return;
  const rec = recentMatch.value;
  if (rec.server && rec.server !== activeServerUrl.value) {
    customServer.value = rec.server;
    saveCustomServer(rec.server);
  }
  if (rec.nickname) {
    nickname.value = rec.nickname;
    saveNickname(rec.nickname);
  }
  roomInput.value = rec.room;
  connectDirect(rec.room, rec.token);
}

function dismissRecentMatch() {
  clearRecentMatch();
  recentMatch.value = null;
}

function cancelConnect() {
  connection.disconnect(true);
  connDetail.value = '';
}

function confirmLeaveRoom() {
  uni.showModal({
    title: '退出房间',
    content: '确定要离开当前房间吗？（对局进行中可在 4 分钟内凭原房号返回）',
    success: res => {
      if (res.confirm) {
        stopReplay();
        voiceController.stop();
        connection.disconnect(true);
        roomCode.value = '';
        roomState.value = null;
        lastPhase = '';
        lastEventSeq = 0;
        recentMatch.value = loadRecentMatch();
      }
    },
  });
}

// ==================== 房间复制与分享 ====================
function copyRoomCode() {
  uni.setClipboardData({
    data: roomCode.value,
    success: () => showToast(`房号 ${roomCode.value} 已复制`),
  });
}

function copyInviteLink() {
  let text = `快来《移糖豆大作战》和我对战！房间号：${roomCode.value}`;
  // #ifdef H5
  if (typeof window !== 'undefined' && window.location) {
    const base = window.location.href.split('#')[0].split('?')[0];
    text = `${base}#/?room=${roomCode.value}`;
  }
  // #endif
  uni.setClipboardData({
    data: text,
    success: () => showToast('邀请链接已复制，快发给好友吧！'),
  });
}

function copyTakeoverCode(code: string) {
  uni.setClipboardData({
    data: code,
    success: () => showToast(`接管口令 ${code} 已复制`),
  });
}

// ==================== 大厅与各阶段指令 ====================
function toggleRoomLock() {
  if (!roomState.value) return;
  audioManager.play('bean_pop');
  connection.send({ type: 'set_room_lock', locked: !roomState.value.locked });
}

function toggleLobbyReady() {
  if (!mySeat.value) return;
  audioManager.play('bean_pop');
  connection.send({ type: 'set_lobby_ready', ready: !mySeat.value.lobby_ready });
}

function onPrepSlotSelect(idx: number) {
  if (Date.now() < suppressNextClickUntil) {
    return;
  }
  if (prepLocked.value) {
    showToast('阵容已锁定，如需修改请先点击解锁');
    return;
  }
  if (selectedPrepIdx.value < 0) {
    selectedPrepIdx.value = idx;
    audioManager.play('bean_pop');
    return;
  }
  if (selectedPrepIdx.value === idx) {
    selectedPrepIdx.value = -1;
    audioManager.play('cancel');
    return;
  }
  const next = moveBeanInsert(localQueue.value, selectedPrepIdx.value, idx);
  localQueue.value = next;
  selectedPrepIdx.value = -1;
  audioManager.play('bean_pop');
  connection.send({ type: 'update_arrangement', queue: next });
}

function measurePrepGridRect(): GridRect | null {
  // #ifdef H5
  if (typeof document !== 'undefined') {
    const el = document.getElementById('prep-bean-grid');
    if (el) {
      const r = el.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) {
        return { left: r.left, top: r.top, width: r.width, height: r.height };
      }
    }
  }
  // #endif
  return dragGridRect;
}

function refreshPrepGridRectAsync() {
  const syncRect = measurePrepGridRect();
  if (syncRect) {
    dragGridRect = syncRect;
    dragState.cellW = syncRect.width / 5;
    dragState.cellH = syncRect.height / 5;
    return;
  }
  try {
    uni
      .createSelectorQuery()
      .select('#prep-bean-grid')
      .boundingClientRect(res => {
        const rect = Array.isArray(res) ? res[0] : res;
        if (rect && rect.width && rect.height) {
          dragGridRect = {
            left: Number(rect.left || 0),
            top: Number(rect.top || 0),
            width: Number(rect.width),
            height: Number(rect.height),
          };
          dragState.cellW = dragGridRect.width / 5;
          dragState.cellH = dragGridRect.height / 5;
        }
      })
      .exec();
  } catch {}
}

function hitTestPrepSlot(clientX: number, clientY: number): number {
  const rect = measurePrepGridRect();
  if (!rect || rect.width <= 0 || rect.height <= 0) return -1;
  dragGridRect = rect;
  const col = Math.max(0, Math.min(4, Math.floor(((clientX - rect.left) / rect.width) * 5)));
  const row = Math.max(0, Math.min(4, Math.floor(((clientY - rect.top) / rect.height) * 5)));
  return row * 5 + col;
}

function beginPrepPress(idx: number, clientX: number, clientY: number, isTouch: boolean) {
  if (prepLocked.value || phase.value !== 'prep' || !isPlayer.value) return;
  const color = localQueue.value[idx];
  if (!color) return;
  refreshPrepGridRectAsync();
  dragStartQueue = localQueue.value.slice();
  dragState.pressing = true;
  dragState.active = false;
  dragState.isTouch = isTouch;
  dragState.originIdx = idx;
  dragState.currentIdx = idx;
  dragState.color = color;
  dragState.startX = clientX;
  dragState.startY = clientY;
  dragState.x = clientX;
  dragState.y = clientY;
  dragState.prevX = clientX;
  dragState.tiltDeg = 0;
}

function updatePrepDragPointer(clientX: number, clientY: number) {
  if (!dragState.pressing) return;
  const threshold = dragState.isTouch ? 8 : 6;
  if (!dragState.active) {
    const dist = Math.hypot(clientX - dragState.startX, clientY - dragState.startY);
    if (dist < threshold) return;
    dragState.active = true;
    selectedPrepIdx.value = -1;
    audioManager.play('bean_pop');
  }
  const dx = clientX - dragState.prevX;
  dragState.prevX = clientX;
  dragState.x = clientX;
  dragState.y = clientY;
  const targetTilt = Math.max(-10, Math.min(10, dx * 0.75));
  dragState.tiltDeg = dragState.tiltDeg * 0.65 + targetTilt * 0.35;

  const targetIdx = hitTestPrepSlot(clientX, clientY);
  if (targetIdx >= 0 && targetIdx < QUEUE_LENGTH && targetIdx !== dragState.currentIdx) {
    localQueue.value = moveBeanInsert(localQueue.value, dragState.currentIdx, targetIdx);
    dragState.currentIdx = targetIdx;
    const now = Date.now();
    if (now - lastShiftSfxAt >= 50) {
      lastShiftSfxAt = now;
      audioManager.play('bean_pop');
    }
  }
}

function finishPrepDrag() {
  if (!dragState.pressing) return;
  const wasActive = dragState.active;
  const changed =
    wasActive &&
    (dragStartQueue.length !== localQueue.value.length ||
      localQueue.value.some((c, i) => c !== dragStartQueue[i]));
  dragState.pressing = false;
  dragState.active = false;
  dragState.originIdx = -1;
  dragState.currentIdx = -1;
  dragState.color = '';
  dragState.tiltDeg = 0;
  unbindWindowDragListeners();
  if (wasActive) {
    suppressNextClickUntil = Date.now() + 260;
    if (changed) {
      audioManager.play('lock_confirm');
      connection.send({ type: 'update_arrangement', queue: localQueue.value });
    }
  }
}

function cancelPrepDrag(revertQueue = true) {
  const wasActive = dragState.active;
  dragState.pressing = false;
  dragState.active = false;
  dragState.originIdx = -1;
  dragState.currentIdx = -1;
  dragState.color = '';
  dragState.tiltDeg = 0;
  unbindWindowDragListeners();
  if (wasActive) {
    suppressNextClickUntil = Date.now() + 260;
    if (revertQueue && dragStartQueue.length === QUEUE_LENGTH) {
      localQueue.value = dragStartQueue.slice();
      audioManager.play('cancel');
    }
  }
}

// #ifdef H5
function onWindowMouseMove(ev: MouseEvent) {
  updatePrepDragPointer(ev.clientX, ev.clientY);
}
function onWindowMouseUp() {
  finishPrepDrag();
}
function onWindowKeyDown(ev: KeyboardEvent) {
  if (ev.key === 'Escape' && (dragState.pressing || dragState.active)) {
    cancelPrepDrag(true);
  }
}
// #endif

function bindWindowDragListeners() {
  // #ifdef H5
  if (typeof window !== 'undefined') {
    window.addEventListener('mousemove', onWindowMouseMove);
    window.addEventListener('mouseup', onWindowMouseUp);
    window.addEventListener('keydown', onWindowKeyDown);
  }
  // #endif
}

function unbindWindowDragListeners() {
  // #ifdef H5
  if (typeof window !== 'undefined') {
    window.removeEventListener('mousemove', onWindowMouseMove);
    window.removeEventListener('mouseup', onWindowMouseUp);
    window.removeEventListener('keydown', onWindowKeyDown);
  }
  // #endif
}

function onPrepMouseDown(idx: number, ev: MouseEvent) {
  if (ev.button !== 0) return;
  beginPrepPress(idx, ev.clientX, ev.clientY, false);
  if (dragState.pressing) {
    bindWindowDragListeners();
  }
}

function extractTouchPoint(ev: unknown): { x: number; y: number } | null {
  const touchEv = ev as { touches?: Array<{ clientX?: number; clientY?: number; pageX?: number; pageY?: number }> };
  const t = touchEv?.touches?.[0];
  if (!t) return null;
  return {
    x: Number(t.clientX ?? t.pageX ?? 0),
    y: Number(t.clientY ?? t.pageY ?? 0),
  };
}

function onPrepTouchStart(idx: number, ev: unknown) {
  const pt = extractTouchPoint(ev);
  if (!pt) return;
  beginPrepPress(idx, pt.x, pt.y, true);
}

function onPrepTouchMove(ev: unknown) {
  if (!dragState.pressing || !dragState.isTouch) return;
  const pt = extractTouchPoint(ev);
  if (!pt) return;
  updatePrepDragPointer(pt.x, pt.y);
}

function onPrepTouchEnd() {
  if (!dragState.pressing || !dragState.isTouch) return;
  finishPrepDrag();
}

function onPrepTouchCancel() {
  if (!dragState.pressing || !dragState.isTouch) return;
  cancelPrepDrag(true);
}

function reverseArrangement() {
  if (prepLocked.value) return;
  const next = localQueue.value.slice().reverse();
  localQueue.value = next;
  selectedPrepIdx.value = -1;
  audioManager.play('bean_pop');
  connection.send({ type: 'update_arrangement', queue: next });
}

function shiftArrangement(delta: number) {
  if (prepLocked.value || localQueue.value.length !== QUEUE_LENGTH) return;
  const next = localQueue.value.slice();
  if (delta < 0) {
    const first = next.shift()!;
    next.push(first);
  } else {
    const last = next.pop()!;
    next.unshift(last);
  }
  localQueue.value = next;
  selectedPrepIdx.value = -1;
  audioManager.play('bean_pop');
  connection.send({ type: 'update_arrangement', queue: next });
}

function applyPreset(kind: 'shuffle' | 'rainbow' | 'grouped') {
  if (prepLocked.value) return;
  const next = makePresetArrangement(kind);
  localQueue.value = next;
  selectedPrepIdx.value = -1;
  audioManager.play('bean_pop');
  connection.send({ type: 'update_arrangement', queue: next });
}

function lockArrangement() {
  if (!isValidArrangement(localQueue.value)) {
    showToast('糖豆排列无效，请重新打乱后再锁定');
    return;
  }
  selectedPrepIdx.value = -1;
  audioManager.play('lock_confirm');
  connection.send({ type: 'lock_arrangement', queue: localQueue.value });
}

function unlockArrangement() {
  audioManager.play('cancel');
  connection.send({ type: 'unlock_arrangement' });
}

function pickRps(choice: RpsChoice) {
  if (roomState.value?.rps?.your_choice || roomState.value?.rps?.reveal) return;
  audioManager.play('bean_pop');
  connection.send({ type: 'rps_pick', choice });
}

function selectAttackColor(color: BeanColor) {
  if (!isMyTurn.value || !roomState.value?.both_connected) return;
  if (selectedAttackColor.value === color) {
    selectedAttackColor.value = '';
    audioManager.play('cancel');
    return;
  }
  selectedAttackColor.value = color;
  audioManager.play('bean_pop');
}

function confirmAttack() {
  if (!isMyTurn.value || !roomState.value?.both_connected || !selectedAttackColor.value) return;
  const color = selectedAttackColor.value;
  selectedAttackColor.value = '';
  audioManager.play('mystery_launch');
  connection.send({ type: 'attack_pick', color });
}

function toggleRematch() {
  if (!mySeat.value) return;
  audioManager.play('bean_pop');
  connection.send({ type: 'rematch_ready', ready: !mySeat.value.rematch_ready });
}

function sendOfflineAction(action: 'keep_waiting' | 'claim_win' | 'issue_takeover') {
  audioManager.play('bean_pop');
  connection.send({ type: 'offline_action', action });
}

function claimTakeoverSeat(code: string) {
  if (!roomCode.value) return;
  connectDirect(roomCode.value, '', code);
}

// ==================== 语音指令 ====================
function sendVoiceInvite() {
  if (!roomState.value?.both_connected) return;
  audioManager.play('bean_pop');
  connection.send({ type: 'voice_invite' });
}

function sendVoiceCancel() {
  connection.send({ type: 'voice_cancel' });
}

function sendVoiceAccept() {
  audioManager.play('lock_confirm');
  connection.send({ type: 'voice_accept' });
}

function sendVoiceReject() {
  audioManager.play('cancel');
  connection.send({ type: 'voice_reject' });
}

function sendVoiceHangup() {
  voiceController.stop();
  connection.send({ type: 'voice_hangup' });
}

function toggleVoiceMute() {
  voiceController.setMuted(!voiceRuntime.localMuted);
}

function startPtt() {
  void voiceController.startHoldToTalk();
}

function stopPtt() {
  voiceController.stopHoldToTalk();
}

// ==================== 终局复盘控制 ====================
function stopReplay() {
  replayPlaying.value = false;
  if (replayTimer) {
    clearTimeout(replayTimer);
    replayTimer = null;
  }
}

function stepReplay(delta: number) {
  stopReplay();
  const maxStep = roomState.value?.reveal?.battle_log?.length || 0;
  replayStep.value = Math.max(0, Math.min(maxStep, replayStep.value + delta));
}

function jumpReplayEnd() {
  stopReplay();
  replayStep.value = roomState.value?.reveal?.battle_log?.length || 0;
}

function scheduleNextReplayTick() {
  const maxStep = roomState.value?.reveal?.battle_log?.length || 0;
  if (!replayPlaying.value || replayStep.value >= maxStep) {
    stopReplay();
    return;
  }
  const intervalMs = Math.max(350, Math.round(1100 / (settings.value.replaySpeed || 1)));
  replayTimer = setTimeout(() => {
    if (!replayPlaying.value) return;
    replayStep.value += 1;
    audioManager.play('bean_pop');
    scheduleNextReplayTick();
  }, intervalMs);
}

function toggleReplayPlay() {
  const maxStep = roomState.value?.reveal?.battle_log?.length || 0;
  if (maxStep === 0) return;
  if (replayPlaying.value) {
    stopReplay();
    return;
  }
  if (replayStep.value >= maxStep) {
    replayStep.value = 0;
  }
  replayPlaying.value = true;
  scheduleNextReplayTick();
}

function phaseText(p: string): string {
  switch (p) {
    case 'lobby':
      return '房间集合';
    case 'prep':
      return '秘密布阵';
    case 'rps':
      return '猜拳定先手';
    case 'battle':
      return '攻击阶段';
    default:
      return '进行中';
  }
}
</script>

<style scoped>
.page-root {
  min-height: 100vh;
  background: radial-gradient(circle at top, #fff9ee 0%, #fff3e0 65%, #fce6c8 100%);
  padding: 0 12px 28px;
}

.toast-banner {
  position: fixed;
  top: 64px;
  left: 50%;
  transform: translateX(-50%);
  background: #3c2618;
  color: #fffdf8;
  padding: 8px 16px;
  z-index: 980;
  max-width: 88vw;
  box-shadow: 0 6px 16px rgba(60, 38, 24, 0.28);
}

.toast-text {
  font-size: 13px;
  font-weight: 700;
  color: #fffdf8;
}

/* ==================== 首页样式 ==================== */
.home-wrap {
  max-width: 520px;
  margin: 0 auto;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.hero-card {
  padding: 16px;
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.hero-head {
  display: flex;
  align-items: center;
  gap: 10px;
}

.hero-logo {
  width: 48px;
  height: 48px;
  border-radius: 12px;
  border: 2px solid #3c2618;
  background: #fff3e0;
}

.hero-titles {
  flex: 1;
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.hero-title {
  font-size: 22px;
  font-weight: 900;
  color: #3c2618;
}

.hero-sub {
  font-size: 12px;
  font-weight: 700;
  color: #765640;
}

.hero-beans {
  display: flex;
  justify-content: space-around;
  padding: 6px 4px;
  background: #fff8ec;
  border: 2px dashed #e6c8a8;
  border-radius: 14px;
}

.hero-bean-img {
  width: 38px;
  height: 38px;
}

.hero-desc {
  font-size: 13px;
  line-height: 1.55;
  color: #5a3d2b;
}

.recent-card {
  padding: 12px 14px;
  background: #e6faee;
  border-color: #34c769;
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 10px;
}

.recent-info {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.recent-title {
  font-size: 14px;
  font-weight: 800;
  color: #146c43;
}

.recent-sub {
  font-size: 12px;
  color: #2f5e44;
}

.recent-actions {
  display: flex;
  gap: 8px;
}

.entry-card {
  padding: 16px;
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.field-group {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.field-label {
  font-size: 13px;
  font-weight: 800;
  color: #5a3d2b;
}

.text-input {
  width: 100%;
  height: 44px;
  min-height: 44px;
  line-height: 24px;
  background: #ffffff;
  border: 2.5px solid #3c2618;
  border-radius: 12px;
  padding: 8px 12px;
  font-size: 15px;
  font-weight: 700;
  color: #3c2618;
}

.btn-block {
  width: 100%;
  font-size: 16px;
  padding: 12px 16px;
}

.btn-half {
  flex: 1;
  font-size: 15px;
  padding: 11px 12px;
}

.btn-sm {
  font-size: 13px;
  padding: 7px 14px;
}

.or-divider {
  display: flex;
  align-items: center;
  gap: 10px;
  margin: 2px 0;
}

.or-line {
  flex: 1;
  height: 1px;
  background: #dfc6ab;
}

.or-text {
  font-size: 12px;
  color: #8c6b54;
  font-weight: 700;
}

.room-row {
  display: flex;
  gap: 8px;
  align-items: center;
}

.room-input {
  flex: 1;
  min-width: 0;
  width: auto;
  letter-spacing: 1px;
  text-transform: uppercase;
}

.entry-actions {
  display: flex;
  gap: 10px;
}

.connecting-box {
  display: flex;
  align-items: center;
  justify-content: space-between;
  background: #fff8db;
  border: 2px solid #c98b00;
  border-radius: 12px;
  padding: 8px 12px;
  gap: 8px;
}

.connecting-text {
  font-size: 13px;
  font-weight: 700;
  color: #7c5200;
}

.conn-error {
  font-size: 12px;
  font-weight: 700;
  color: #b71c1c;
}

.home-footer {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 8px;
  padding: 4px 0;
}

.server-chip {
  background: #fffdf8;
  padding: 6px 14px;
  box-shadow: 0 2px 0 rgba(60, 38, 24, 0.16);
}

.server-chip-text {
  font-size: 12px;
  font-weight: 800;
  color: #0d4d8f;
}

.footer-link {
  font-size: 12px;
  color: #765640;
  font-weight: 700;
}

.footer-sep {
  color: #b7957b;
}

/* ==================== 房间内通用样式 ==================== */
.room-wrap {
  max-width: 640px;
  margin: 0 auto;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.stage-card,
.turn-card,
.attack-card,
.queue-card,
.log-card,
.winner-card,
.replay-card {
  padding: 14px;
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.stage-head,
.section-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 8px;
}

.head-left {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.stage-title {
  font-size: 17px;
  font-weight: 900;
  color: #3c2618;
}

.stage-sub,
.section-meta {
  font-size: 12px;
  font-weight: 700;
  color: #765640;
}

.section-title {
  font-size: 15px;
  font-weight: 800;
  color: #3c2618;
}

.stage-hint,
.prep-tip {
  font-size: 13px;
  line-height: 1.5;
  color: #5a3d2b;
}

.stage-actions {
  display: flex;
  gap: 10px;
}

.mini-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 5px 12px;
  font-size: 12px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
  box-shadow: 0 2px 0 rgba(60, 38, 24, 0.16);
}

.timer-pill {
  padding: 5px 12px;
  font-size: 15px;
  font-weight: 900;
  background: #fff8db;
  color: #3c2618;
}

.timer-pill.is-paused {
  background: #e6f3ff;
  color: #0d4d8f;
}

.timer-pill.is-urgent {
  background: #ff5252;
  color: #ffffff;
  border-color: #8c0f0f;
}

/* ==================== LOBBY 座位卡片 ==================== */
.seat-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 10px;
}

.seat-card {
  background: #fff9ee;
  border: 2.5px solid #3c2618;
  border-radius: 14px;
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.seat-card.is-me {
  background: #eef7ff;
  border-color: #3399ff;
}

.seat-card.is-ready {
  background: #e8faef;
  border-color: #34c769;
}

.seat-card.is-empty {
  border-style: dashed;
  opacity: 0.78;
}

.seat-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.seat-role {
  font-size: 12px;
  font-weight: 800;
  color: #765640;
}

.me-tag {
  font-size: 10px;
  font-weight: 800;
  padding: 1px 6px;
  border-radius: 999px;
  background: #3399ff;
  color: #ffffff;
}

.seat-name {
  font-size: 16px;
  font-weight: 900;
  color: #3c2618;
}

.seat-meta {
  font-size: 11px;
  color: #765640;
}

.seat-badge {
  align-self: flex-start;
  font-size: 11px;
  font-weight: 800;
  padding: 2px 8px;
  border-radius: 999px;
  border: 1.5px solid #3c2618;
}

.badge-ready {
  background: #34c769;
  color: #ffffff;
}

.badge-wait {
  background: #ffc928;
  color: #3c2618;
}

.badge-empty {
  background: #f0e4d5;
  color: #765640;
}

/* ==================== PREP 5x5 糖豆网格 ==================== */
.bean-grid {
  display: grid;
  grid-template-columns: repeat(5, minmax(0, 1fr));
  gap: 6px;
}

.bean-grid.is-prep-draggable {
  touch-action: none;
  user-select: none;
}

.prep-slot-wrap {
  cursor: grab;
  user-select: none;
}

.prep-slot-wrap:active {
  cursor: grabbing;
}

.drag-ghost-card {
  position: fixed;
  pointer-events: none;
  z-index: 900;
  border: 3px solid #ff6b57;
  border-radius: 15px;
  padding: 4px 5px 5px;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: space-between;
  box-shadow: 0 14px 26px rgba(60, 38, 24, 0.34), 0 4px 0 rgba(60, 38, 24, 0.24);
  will-change: left, top, transform;
}

.ghost-head {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.ghost-num {
  font-size: 10px;
  font-weight: 800;
  color: #765640;
}

.ghost-tag {
  font-size: 9px;
  font-weight: 800;
  padding: 1px 4px;
  border-radius: 6px;
  color: #ffffff;
}

.ghost-tag.tag-bottom {
  background: #ff6b57;
}

.ghost-tag.tag-tail {
  background: #9b72f2;
}

.ghost-img {
  width: 38px;
  height: 38px;
}

.ghost-name {
  font-size: 11px;
  font-weight: 800;
  line-height: 1;
}

.preset-row {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  justify-content: center;
}

.spectator-box {
  align-items: center;
  text-align: center;
  padding: 24px 14px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.mystery-icon {
  width: 56px;
  height: 56px;
}

.spectator-text {
  font-size: 13px;
  font-weight: 700;
  color: #5a3d2b;
  line-height: 1.5;
}

/* ==================== RPS 猜拳 ==================== */
.rps-status-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 8px;
}

.rps-peer-pill {
  font-size: 12px;
  font-weight: 800;
  color: #5a3d2b;
  background: #fff3e0;
  padding: 3px 10px;
  border-radius: 999px;
  border: 1.5px solid #3c2618;
}

.rps-choice-grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 10px;
}

.rps-card {
  border: 3px solid #3c2618;
  border-radius: 16px;
  padding: 14px 8px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
  box-shadow: 0 4px 0 rgba(60, 38, 24, 0.18);
}

.rps-card.is-picked {
  border-color: #3399ff;
  box-shadow: 0 0 0 3px rgba(51, 153, 255, 0.35);
  transform: translateY(-2px);
}

.rps-card.is-disabled {
  opacity: 0.45;
  pointer-events: none;
}

.rps-img {
  width: 56px;
  height: 56px;
}

.rps-label {
  font-size: 15px;
  font-weight: 900;
  color: #3c2618;
}

.rps-reveal-box {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.rps-vs-row {
  display: flex;
  align-items: center;
  justify-content: space-around;
  gap: 8px;
}

.rps-side-card {
  flex: 1;
  background: #fff9ee;
  border: 2.5px solid #3c2618;
  border-radius: 14px;
  padding: 12px 8px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
}

.rps-side-name {
  font-size: 13px;
  font-weight: 800;
}

.rps-big-img {
  width: 60px;
  height: 60px;
}

.rps-timeout-tag {
  font-size: 13px;
  font-weight: 800;
  color: #b71c1c;
  padding: 18px 0;
}

.rps-choice-name {
  font-size: 14px;
  font-weight: 800;
  color: #5a3d2b;
}

.rps-vs-badge {
  font-size: 20px;
  font-weight: 900;
  color: #ff6b57;
}

.rps-result-banner {
  background: #fff8db;
  border: 2px solid #c98b00;
  border-radius: 12px;
  padding: 10px;
  text-align: center;
}

.rps-result-text {
  font-size: 15px;
  font-weight: 900;
  color: #5c3c00;
}

/* ==================== BATTLE 攻击阶段 ==================== */
.battle-wrap {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.turn-card {
  flex-direction: row;
  align-items: center;
  justify-content: space-between;
}

.turn-card.turn-mine {
  background: #e9faef;
  border-color: #34c769;
}

.turn-card.turn-urgent {
  background: #fff0ee;
  border-color: #ff5252;
}

.turn-left {
  flex: 1;
  display: flex;
  flex-direction: column;
  gap: 3px;
}

.turn-title {
  font-size: 16px;
  font-weight: 900;
  color: #3c2618;
}

.turn-sub {
  font-size: 12px;
  color: #5a3d2b;
}

.color-picker-row {
  display: grid;
  grid-template-columns: repeat(5, minmax(0, 1fr));
  gap: 8px;
}

.color-btn {
  position: relative;
  border: 3px solid #3c2618;
  border-radius: 14px;
  padding: 8px 4px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4px;
  box-shadow: 0 3px 0 rgba(60, 38, 24, 0.16);
  transition: transform 0.12s ease, box-shadow 0.12s ease;
}

.color-btn.is-selected {
  transform: translateY(-4px) scale(1.05);
  box-shadow: 0 6px 0 rgba(60, 38, 24, 0.28), 0 0 0 3px rgba(52, 199, 105, 0.38);
  z-index: 2;
}

.color-picked-badge {
  position: absolute;
  top: -7px;
  right: -6px;
  width: 20px;
  height: 20px;
  line-height: 18px;
  text-align: center;
  font-size: 12px;
  font-weight: 900;
  color: #ffffff;
  background: #34c769;
  border: 2px solid #3c2618;
  border-radius: 999px;
}

.attack-confirm-btn {
  margin-top: 2px;
}

.color-btn.is-disabled {
  opacity: 0.42;
  pointer-events: none;
  box-shadow: none;
}

.color-btn-img {
  width: 36px;
  height: 36px;
}

.color-btn-name {
  font-size: 12px;
  font-weight: 900;
}

.incoming-alert {
  border-radius: 12px;
  padding: 8px 12px;
  border: 2px solid;
}

.alert-hit {
  background: #ffeae9;
  border-color: #ff5252;
  color: #a61c1c;
}

.alert-miss {
  background: #e6faee;
  border-color: #34c769;
  color: #146c43;
}

.incoming-alert-text {
  font-size: 12px;
  font-weight: 800;
}

.tab-row {
  display: flex;
  gap: 8px;
}

.tab-pill {
  flex: 1;
  text-align: center;
  padding: 6px 10px;
  font-size: 13px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
}

.log-list {
  display: flex;
  flex-direction: column;
  gap: 6px;
  max-height: 200px;
  overflow-y: auto;
}

.log-empty {
  font-size: 12px;
  color: #8c6b54;
  text-align: center;
  padding: 10px 0;
}

.log-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 6px 10px;
  background: #fff8ee;
  border-radius: 10px;
  border: 1.5px solid #e6c8a8;
}

.log-turn {
  font-size: 12px;
  font-weight: 800;
  color: #765640;
  white-space: nowrap;
}

.log-detail {
  font-size: 12px;
  font-weight: 700;
  color: #3c2618;
  text-align: right;
}

/* ==================== FINISHED 终局揭晓与复盘 ==================== */
.reveal-wrap {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.banner-win {
  background: #e6faee;
  border-color: #34c769;
}

.banner-lose {
  background: #fff2ef;
  border-color: #ff6b57;
}

.banner-neutral {
  background: #fff8db;
  border-color: #ffc928;
}

.winner-title {
  font-size: 19px;
  font-weight: 900;
  color: #3c2618;
}

.winner-sub {
  font-size: 12px;
  font-weight: 700;
  color: #5a3d2b;
}

.rematch-row {
  display: flex;
  align-items: center;
  gap: 10px;
  flex-wrap: wrap;
}

.rematch-hint {
  font-size: 12px;
  font-weight: 800;
  color: #5a3d2b;
}

.stats-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 10px;
}

.stat-card {
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.stat-name {
  font-size: 14px;
  font-weight: 900;
  color: #3c2618;
}

.stat-line {
  font-size: 12px;
  color: #5a3d2b;
  font-weight: 700;
}

.replay-controls {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.replay-desc-box {
  background: #fff8db;
  border: 2px solid #c98b00;
  border-radius: 12px;
  padding: 8px 12px;
}

.replay-desc-text {
  font-size: 13px;
  font-weight: 800;
  color: #5c3c00;
  line-height: 1.45;
}

.replay-board {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.board-title {
  font-size: 13px;
  font-weight: 800;
  color: #3c2618;
}
</style>
