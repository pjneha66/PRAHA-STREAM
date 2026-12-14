import type { RadioStation } from './radioService';

/**
 * The radio's own shelf: favourites, the last stations tuned, and streams the
 * user pasted themselves. Ported from VyseTV's `radio_library.dart`, which
 * keeps the same three lists in its preferences.
 *
 * Favourites and recents are capped the way the reference caps them (30 recent,
 * no cap on favourites), and every read self-heals: a corrupt entry is dropped
 * rather than failing the whole shelf.
 */

const FAVOURITES_KEY = 'praha.radio.favorites.v1';
const RECENTS_KEY = 'praha.radio.recents.v1';
const CUSTOM_KEY = 'praha.radio.custom.v1';
const MAX_RECENTS = 30;

function read(key: string): RadioStation[] {
  try {
    const raw = localStorage.getItem(key);
    const parsed = raw ? (JSON.parse(raw) as unknown) : [];
    if (!Array.isArray(parsed)) return [];
    return parsed.filter((station): station is RadioStation =>
      Boolean(station)
      && typeof station === 'object'
      && typeof (station as RadioStation).id === 'string'
      && typeof (station as RadioStation).name === 'string'
      && typeof (station as RadioStation).streamUrl === 'string');
  } catch {
    return [];
  }
}

function write(key: string, stations: RadioStation[]): void {
  try {
    localStorage.setItem(key, JSON.stringify(stations));
  } catch {
    // Quota or storage unavailable — the shelf is best-effort.
  }
}

export const readRadioFavourites = (): RadioStation[] => read(FAVOURITES_KEY);
export const readRadioRecents = (): RadioStation[] => read(RECENTS_KEY);
export const readRadioCustoms = (): RadioStation[] => read(CUSTOM_KEY);

export const isRadioFavourite = (id: string): boolean =>
  readRadioFavourites().some((station) => station.id === id);

export function setRadioFavourite(station: RadioStation, favourite: boolean): RadioStation[] {
  const next = readRadioFavourites().filter((entry) => entry.id !== station.id);
  if (favourite) next.unshift(station);
  write(FAVOURITES_KEY, next);
  return next;
}

export const toggleRadioFavourite = (station: RadioStation): RadioStation[] =>
  setRadioFavourite(station, !isRadioFavourite(station.id));

/** One station per id, newest first, capped. */
export function recordRadioRecent(station: RadioStation): RadioStation[] {
  const next = [station, ...readRadioRecents().filter((entry) => entry.id !== station.id)].slice(0, MAX_RECENTS);
  write(RECENTS_KEY, next);
  return next;
}

export function clearRadioRecents(): void {
  try {
    localStorage.removeItem(RECENTS_KEY);
  } catch {
    // Nothing to clear.
  }
}

export function addRadioCustom(station: RadioStation): RadioStation[] {
  const next = [station, ...readRadioCustoms().filter((entry) => entry.id !== station.id)];
  write(CUSTOM_KEY, next);
  return next;
}

export function removeRadioCustom(id: string): RadioStation[] {
  const next = readRadioCustoms().filter((entry) => entry.id !== id);
  write(CUSTOM_KEY, next);
  return next;
}

/**
 * A pasted stream URL as a station. Only http(s) is accepted, and the name is
 * the host when the user types nothing else — a stream with no name is still a
 * stream, and hiding it behind an error helps nobody.
 */
export function radioStationFromUrl(
  url: string,
  name?: string,
): RadioStation | null {
  const trimmed = (url || '').trim();
  if (!/^https?:\/\//i.test(trimmed)) return null;
  let host = '';
  try {
    host = new URL(trimmed).hostname.replace(/^www\./, '');
  } catch {
    return null;
  }
  const label = (name || '').trim() || host;
  return {
    id: `custom:${trimmed}`,
    name: label,
    streamUrl: trimmed,
    genre: 'My stream',
    tags: [],
    country: '',
    countryCode: '',
    codec: '',
    bitrate: 0,
    homepage: host ? `https://${host}` : undefined,
    source: 'custom',
  };
}
