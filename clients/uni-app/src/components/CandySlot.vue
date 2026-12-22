<template>
  <view
    class="candy-slot"
    :class="[
      compact ? 'is-compact' : '',
      selected ? 'is-selected' : '',
      dragging ? 'is-dragging' : '',
      dropTarget ? 'is-drop-target' : '',
      kickHighlight ? 'is-kick' : '',
      empty ? 'is-empty' : '',
    ]"
    :style="slotStyle"
    @click="$emit('select', index)"
  >
    <view class="slot-head">
      <text class="slot-num">#{{ index + 1 }}</text>
      <text v-if="index === 0" class="slot-tag tag-bottom">队底</text>
      <text v-else-if="index === 24" class="slot-tag tag-tail">队尾</text>
    </view>
    <view class="slot-body">
      <image
        v-if="!empty && beanMeta"
        :src="beanMeta.img"
        class="bean-img"
        mode="aspectFit"
      />
      <view v-else class="empty-dot" />
    </view>
    <text v-if="!compact && !empty && beanMeta" class="bean-name" :style="{ color: beanMeta.text }">
      {{ beanMeta.short }}
    </text>
  </view>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { BeanColor } from '../core/protocol';
import { BEAN_META } from '../core/theme';

const props = withDefaults(
  defineProps<{
    index: number;
    color?: BeanColor | '';
    compact?: boolean;
    selected?: boolean;
    dragging?: boolean;
    dropTarget?: boolean;
    kickHighlight?: boolean;
  }>(),
  {
    color: '',
    compact: false,
    selected: false,
    dragging: false,
    dropTarget: false,
    kickHighlight: false,
  },
);

defineEmits<{
  (e: 'select', index: number): void;
}>();

const empty = computed(() => !props.color || !(props.color in BEAN_META));
const beanMeta = computed(() => (props.color && props.color in BEAN_META ? BEAN_META[props.color as BeanColor] : null));

const slotStyle = computed(() => {
  if (props.kickHighlight) {
    return { backgroundColor: '#ffe0db', borderColor: '#ff5252' };
  }
  if (empty.value) {
    return { backgroundColor: '#f6efe6', borderColor: '#dfc6ab' };
  }
  return {
    backgroundColor: beanMeta.value?.bg || '#fffdf8',
    borderColor: props.selected ? '#3399ff' : '#3c2618',
  };
});
</script>

<style scoped>
.candy-slot {
  position: relative;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: space-between;
  border: 2.5px solid #3c2618;
  border-radius: 14px;
  padding: 4px 3px 5px;
  min-height: 70px;
  box-shadow: 0 3px 0 rgba(60, 38, 24, 0.16);
  transition: transform 0.14s ease, box-shadow 0.14s ease, background-color 0.14s ease;
  user-select: none;
}

.candy-slot.is-compact {
  min-height: 50px;
  border-radius: 11px;
  border-width: 2px;
  padding: 3px 2px;
  box-shadow: 0 2px 0 rgba(60, 38, 24, 0.12);
}

.candy-slot.is-empty {
  border-style: dashed;
  box-shadow: none;
  opacity: 0.72;
}

.candy-slot.is-selected {
  border-width: 3px;
  border-color: #3399ff;
  transform: translateY(-3px) scale(1.04);
  box-shadow: 0 6px 12px rgba(51, 153, 255, 0.28);
  z-index: 2;
}

.candy-slot.is-dragging {
  background-color: #f6eadb !important;
  border-style: dashed;
  border-color: #ff6b57 !important;
  box-shadow: inset 0 2px 6px rgba(60, 38, 24, 0.14);
  transform: scale(0.95);
}

.candy-slot.is-dragging .bean-img,
.candy-slot.is-dragging .bean-name {
  opacity: 0.18;
}

.candy-slot.is-drop-target {
  border-color: #ff6b57;
  box-shadow: 0 0 0 3px rgba(255, 107, 87, 0.32);
}

.candy-slot.is-kick {
  border-width: 3px;
  transform: scale(1.05);
  box-shadow: 0 0 0 3px rgba(255, 82, 82, 0.32);
  animation: kick-shake 0.32s ease infinite alternate;
}

@keyframes kick-shake {
  from {
    transform: scale(1.04) rotate(-2deg);
  }
  to {
    transform: scale(1.06) rotate(2deg);
  }
}

.slot-head {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0 2px;
}

.slot-num {
  font-size: 10px;
  font-weight: 800;
  color: #765640;
  line-height: 1;
}

.slot-tag {
  font-size: 9px;
  font-weight: 800;
  padding: 1px 4px;
  border-radius: 6px;
  line-height: 1.1;
}

.tag-bottom {
  background: #ff6b57;
  color: #ffffff;
}

.tag-tail {
  background: #9b72f2;
  color: #ffffff;
}

.slot-body {
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
  width: 100%;
  padding: 2px 0;
}

.bean-img {
  width: 34px;
  height: 34px;
}

.candy-slot.is-compact .bean-img {
  width: 26px;
  height: 26px;
}

.empty-dot {
  width: 14px;
  height: 14px;
  border-radius: 999px;
  background: rgba(118, 86, 64, 0.16);
}

.bean-name {
  font-size: 10px;
  font-weight: 800;
  line-height: 1;
}
</style>
