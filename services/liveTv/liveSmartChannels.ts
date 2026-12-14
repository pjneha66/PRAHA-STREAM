// Smart channel groups: VyseTV's `live_smart_channels.dart`.
//
// A keyword group you name yourself — "Motorsports: F1, MotoGP" — that gathers
// every channel those words match: the built-in catalogue first, then the M3U
// playlists you loaded and the channels you starred. One rule is one chip on the
// Channels tab, and the groups are kept on this device by the same store the
// rest of Live TV uses.

import { HardcodedChannels } from './hardcodedChannels';
import type { FavoriteChannel } from './liveFavorites';
import { liveItemFromFavorite, liveItemFromM3u, type LiveItem } from './liveItems';
import type { HardcodedChannel, M3uPlaylist } from './models';

const STORAGE_KEY = 'praha.live.smart.v1';

export interface SmartChannelRule {
  id: string;
  label: string;
  keywords: string[];
}

/** A label as the rule's key: `Motorsports!` is `motorsports`. */
function idFor(label: string): string {
  const slug = label.trim().toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  return slug || `rule-${Date.now().toString(36)}`;
}

function readStored(): SmartChannelRule[] {
  try {
    const raw = globalThis.localStorage?.getItem(STORAGE_KEY);
    if (!raw) return [];
    const parsed: unknown = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    const out: SmartChannelRule[] = [];
    for (const item of parsed) {
      if (!item || typeof item !== 'object') continue;
      const record = item as Record<string, unknown>;
      const id = String(record.id ?? '').trim();
      const label = String(record.label ?? '').trim();
      const keywords = (Array.isArray(record.keywords) ? record.keywords : [])
        .map((keyword) => String(keyword ?? '').trim())
        .filter(Boolean);
      if (!id || !label || !keywords.length) continue;
      out.push({ id, label, keywords });
    }
    return out;
  } catch {
    return [];
  }
}

function writeStored(rules: SmartChannelRule[]): void {
  try {
    globalThis.localStorage?.setItem(STORAGE_KEY, JSON.stringify(rules));
  } catch {
    // The groups stay for this run; the store is shut.
  }
}

/** Every group on this device, in the order it was made. */
export function readSmartRules(): SmartChannelRule[] {
  return readStored();
}

/** Adds a group, replacing one of the same label: the words are the group. */
export function addSmartRule(label: string, keywords: readonly string[]): SmartChannelRule[] {
  const cleanLabel = label.trim();
  const cleanKeywords = keywords.map((keyword) => keyword.trim()).filter(Boolean);
  if (!cleanLabel || !cleanKeywords.length) return readStored();
  const id = idFor(cleanLabel);
  const next = [
    ...readStored().filter((rule) => rule.id !== id),
    { id, label: cleanLabel, keywords: cleanKeywords },
  ];
  writeStored(next);
  return next;
}

export function removeSmartRule(id: string): SmartChannelRule[] {
  const next = readStored().filter((rule) => rule.id !== id);
  writeStored(next);
  return next;
}

/** Whether one built-in channel is in [rule] — its name, short name, category and keywords. */
export function smartMatchesFeatured(rule: SmartChannelRule, channel: HardcodedChannel): boolean {
  const haystack = `${channel.name} ${channel.shortName} ${channel.category} ${channel.keywords.join(' ')}`;
  // The channel's own exclusions travel with the rule: a "PPV Main Event" is
  // not "sky sports" because one of its words matched.
  return HardcodedChannels.matches(haystack, rule.keywords, channel.exclude);
}

/**
 * The playable channels [rule] gathers, favourites first, then the playlists —
 * one entry per stream, because the same channel is often in both.
 */
export function smartMatchingItems(
  rule: SmartChannelRule,
  playlists: readonly M3uPlaylist[] = [],
  favorites: readonly FavoriteChannel[] = [],
): LiveItem[] {
  const seen = new Set<string>();
  const out: LiveItem[] = [];
  for (const favorite of favorites) {
    const haystack = `${favorite.title} ${favorite.from ?? ''}`;
    if (HardcodedChannels.matches(haystack, rule.keywords) && !seen.has(favorite.url)) {
      seen.add(favorite.url);
      out.push(liveItemFromFavorite(favorite));
    }
  }
  for (const playlist of playlists) {
    for (const channel of playlist.channels) {
      const haystack = `${channel.name} ${channel.group} ${channel.tvgName ?? ''}`;
      if (HardcodedChannels.matches(haystack, rule.keywords) && !seen.has(channel.url)) {
        seen.add(channel.url);
        out.push(liveItemFromM3u(channel, playlist.name));
      }
    }
  }
  return out;
}
