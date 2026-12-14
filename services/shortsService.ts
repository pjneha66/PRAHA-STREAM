import type { InstalledAddon, MediaItem, StremioCatalog } from '../types';
import type { PluginEntry } from './jsPlugins';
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

/**
 * What marks a catalog as shorts.
 *
 * VyseTV's contract (`docs/scraper-plugins.md`): a catalog of type `shorts` is
 * a shorts catalog, and a plugin that gives itself the type `shorts` does short
 * dramas. A Stremio catalog has no such type, so its id or its name is the only
 * thing left — one a site calls "Silent shorts" is a short even though its type
 * is `series`.
 */
const SHORTS_MARKER = /short/i;
const SHORTS_TYPE = 'shorts';

/**
 * What a plugin is asked for a short drama, in the reference's own words: the
 * type a plugin understands is `tv`, and `isShorts` is what tells a
 * shorts-capable plugin that the title is one.
 */
export const SHORTS_QUERY = { type: 'tv', isShorts: true } as const;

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

export function isShortsCatalog(catalog: Pick<StremioCatalog, 'id' | 'name'> & { type?: string }): boolean {
  if ((catalog.type || '').toLowerCase() === SHORTS_TYPE) return true;
  return SHORTS_MARKER.test(catalog.id || '') || SHORTS_MARKER.test(catalog.name || '');
}

/**
 * A plugin repository's shorts catalogs.
 *
 * VyseTV lists a plugin's catalogs of type `shorts` on its Shorts page, and a
 * plugin whose own `types` name `shorts` is a short-drama plugin — so a catalog
 * of its own joining the list is what that plugin is for. A plugin that only
 * does shorts is never asked for films and shows, which is the caller's rule to
 * keep, not this one's.
 */
export function pluginShortsCatalogs(
  plugin: Pick<PluginEntry, 'name' | 'types' | 'catalogs'>,
): Array<{ catalog: StremioCatalog; title: string }> {
  const declared = (plugin.types || []).map((type) => type.toLowerCase());
  const isShortsPlugin = declared.includes(SHORTS_TYPE);
  const out: Array<{ catalog: StremioCatalog; title: string }> = [];
  for (const catalog of plugin.catalogs || []) {
    // A short-drama plugin's own catalogs are all shorts; otherwise only the
    // catalogs it declares as `shorts` are.
    if (!isShortsPlugin && (catalog.type || '').toLowerCase() !== SHORTS_TYPE) continue;
    out.push({
      catalog: { ...catalog, type: SHORTS_TYPE },
      title: catalog.name || plugin.name,
    });
  }
  return out;
}

/**
 * Every shorts catalog among the installed addons, in install order. An addon
 * that is switched off contributes nothing: its row would be a request nobody
 * asked for.
 */
export function shortsCatalogs(addons: InstalledAddon[]): ShortsCatalog[] {
  const out: ShortsCatalog[] = [];
  const seen = new Set<string>();
  for (const addon of addons) {
    if (!addon?.enabled || !addon.manifest) continue;
    if (addon.features?.catalog === false) continue;
    // A resource is an object once installed (`normalizeResources`), and a bare
    // name before that — a stored addon from an older build still reads.
    const listsCatalogs = (addon.manifest.resources || []).some((resource) =>
      (typeof resource === 'string' ? resource : resource?.name) === 'catalog');
    if (!listsCatalogs) continue;
    // One catalog is one row, whichever list it came from: a plugin's catalog
    // and the addon's own with the same id are the same row. The type is not
    // part of the key — the plugin path retypes the catalog to `shorts` on
    // purpose, so a key with the type would list the same row twice.
    const push = (catalog: StremioCatalog, title: string) => {
      const key = `${addon.manifestUrl}:${catalog.id}`;
      if (seen.has(key)) return;
      seen.add(key);
      out.push({ addon, catalog, title });
    };
    // A plugin repository's short-drama plugins: VyseTV lists a plugin's
    // catalogs when its own `types` name `shorts`, and asks them for `shorts`
    // rather than the type it was written for.
    const plugins = Array.isArray(addon.plugins)
      ? (addon.plugins as unknown as Array<Pick<PluginEntry, 'name' | 'types' | 'catalogs'>>)
      : [];
    for (const { catalog } of plugins.flatMap((plugin) => pluginShortsCatalogs(plugin))) {
      push(catalog, catalog.name || addon.manifest.name);
    }
    // Every addon's own shorts catalogs follow, whether or not it also has
    // plugins: an extension can be both, and one list must not hide the other.
    for (const catalog of addon.manifest.catalogs || []) {
      if (!isShortsCatalog(catalog)) continue;
      push(catalog, catalog.name || `${addon.manifest.name} shorts`);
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
