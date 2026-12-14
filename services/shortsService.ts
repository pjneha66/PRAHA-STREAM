import type { InstalledAddon, MediaItem, StremioCatalog } from '../types';
import { fetchStremioCatalog } from './stremioService';

/**
 * Shorts: the catalogs of short films across the addons already installed.
 *
 * VyseTV has no separate shorts source — a short is a catalog like any other,
 * marked only by what it is called. Its own example repository ships one that
 * way (`examples/stremio-static/manifest.json` in vyse-extensions, catalog
 * `pdshorts` / "Silent shorts" of type `series`), and the same is true of
 * every public-domain and film-short addon: the catalog's id or its name says
 * "short".
 *
 * So the tab is built from the addons that are installed, and the VyseTV
 * example is offered as a one-tap install rather than bundled — its catalog
 * lives in a public repository, and a stream that a user did not install is a
 * source they did not choose.
 */

/** What marks a catalog as shorts: its id or its name, never its type. */
const SHORTS_MARKER = /short/i;

export interface ShortsCatalog {
  addon: InstalledAddon;
  catalog: StremioCatalog;
  title: string;
}

/**
 * The VyseTV example addon's own manifest. Its catalogs are static JSON files
 * in a public repository (public-domain films and silent shorts).
 */
export const SHORTS_ADDON_URL =
  'https://gitlab.com/ayman707-ux/vyse-extensions/-/raw/main/examples/stremio-static/manifest.json';

export const SHORTS_ADDON_NAME = 'Public Domain Classics (VyseTV example)';

export function isShortsCatalog(catalog: Pick<StremioCatalog, 'id' | 'name'>): boolean {
  return SHORTS_MARKER.test(catalog.id || '') || SHORTS_MARKER.test(catalog.name || '');
}

/**
 * Every shorts catalog among the installed addons, in install order. An addon
 * that is switched off contributes nothing: its row would be a request nobody
 * asked for.
 */
export function shortsCatalogs(addons: InstalledAddon[]): ShortsCatalog[] {
  const out: ShortsCatalog[] = [];
  for (const addon of addons) {
    if (!addon?.enabled || !addon.manifest) continue;
    if (addon.features?.catalog === false) continue;
    if (!addon.manifest.resources?.some((resource) => resource.name === 'catalog')) continue;
    for (const catalog of addon.manifest.catalogs || []) {
      if (!isShortsCatalog(catalog)) continue;
      out.push({
        addon,
        catalog,
        title: catalog.name || `${addon.manifest.name} shorts`,
      });
    }
  }
  return out;
}

/** True when the VyseTV example is already installed, under any of its names. */
export function hasShortsExample(addons: InstalledAddon[]): boolean {
  return addons.some((addon) =>
    addon.manifestUrl === SHORTS_ADDON_URL
    || addon.manifest?.id === 'community.vysetv.example.public-domain-classics');
}

/** One row of the tab. A failing catalog empties its row, never the tab. */
export async function fetchShortsRow(row: ShortsCatalog, skip = 0): Promise<MediaItem[]> {
  try {
    return await fetchStremioCatalog(row.addon, row.catalog, { skip });
  } catch {
    return [];
  }
}

/** Every row at once, in order, each empty rather than failing the tab. */
export async function fetchShorts(shorts: ShortsCatalog[]): Promise<Array<ShortsCatalog & { items: MediaItem[] }>> {
  const rows = await Promise.all(
    shorts.map(async (row) => ({ ...row, items: await fetchShortsRow(row) })),
  );
  return rows.filter((row) => row.items.length > 0);
}
