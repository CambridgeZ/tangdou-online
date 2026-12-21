import type { BeanColor, RpsChoice } from './protocol';

export interface BeanMeta {
  id: BeanColor;
  name: string;
  short: string;
  color: string;
  bg: string;
  text: string;
  img: string;
}

export interface RpsMeta {
  id: RpsChoice;
  name: string;
  color: string;
  bg: string;
  img: string;
}

export const BEAN_META: Record<BeanColor, BeanMeta> = {
  red: {
    id: 'red',
    name: '红豆',
    short: '红',
    color: '#ff5252',
    bg: '#ffeae9',
    text: '#a61c1c',
    img: '/static/beans/bean_red.png',
  },
  green: {
    id: 'green',
    name: '绿豆',
    short: '绿',
    color: '#34c769',
    bg: '#e6faee',
    text: '#156b35',
    img: '/static/beans/bean_green.png',
  },
  blue: {
    id: 'blue',
    name: '蓝豆',
    short: '蓝',
    color: '#3399ff',
    bg: '#e6f3ff',
    text: '#0d4d8f',
    img: '/static/beans/bean_blue.png',
  },
  yellow: {
    id: 'yellow',
    name: '黄豆',
    short: '黄',
    color: '#ffc928',
    bg: '#fff8db',
    text: '#855800',
    img: '/static/beans/bean_yellow.png',
  },
  brown: {
    id: 'brown',
    name: '褐豆',
    short: '褐',
    color: '#9a5d2a',
    bg: '#f5e9de',
    text: '#583113',
    img: '/static/beans/bean_brown.png',
  },
};

export const MYSTERY_BEAN_IMG = '/static/beans/bean_mystery.png';

export const RPS_META: Record<RpsChoice, RpsMeta> = {
  rock: {
    id: 'rock',
    name: '石头',
    color: '#ff6b57',
    bg: '#ffede9',
    img: '/static/rps/rps_rock.png',
  },
  scissors: {
    id: 'scissors',
    name: '剪刀',
    color: '#3399ff',
    bg: '#e7f3ff',
    img: '/static/rps/rps_scissors.png',
  },
  paper: {
    id: 'paper',
    name: '布',
    color: '#34c769',
    bg: '#e7faee',
    img: '/static/rps/rps_paper.png',
  },
};

export function formatMs(ms: number): string {
  const totalSec = Math.max(0, Math.ceil(Number(ms || 0) / 1000));
  const m = Math.floor(totalSec / 60);
  const s = totalSec % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

export function formatSec(sec: number): string {
  const safe = Math.max(0, Math.floor(sec));
  const m = Math.floor(safe / 60);
  const s = safe % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}
