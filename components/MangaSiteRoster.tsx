import React, { useMemo, useState } from 'react';
import { ChevronDown, Search } from 'lucide-react';
import {
  MANGA_SITES, isMangaSitePorted, mangaSitesByLanguage, type MangaSite,
} from '../services/mangaSites';
import './manga-sources.css';

/**
 * The manga sites VyseTV ships, as a roster.
 *
 * PRAHA's own Manga page reads three engines; VyseTV's roster is 264 sites
 * across 22 parser families (`services/mangaSites.ts`). Listing them here is
 * what makes the gap visible instead of invisible: the ones PRAHA can read
 * today are marked, and the rest say which engine they would need — so a site
 * that does not appear in a search is explained rather than mysterious.
 */
export default function MangaSiteRoster() {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');
  const [onlyPorted, setOnlyPorted] = useState(false);

  const groups = useMemo(() => {
    const needle = query.trim().toLowerCase();
    const matches = (site: MangaSite) =>
      (!needle || site.name.toLowerCase().includes(needle) || site.base.toLowerCase().includes(needle))
      && (!onlyPorted || isMangaSitePorted(site));
    if (!needle && !onlyPorted) return mangaSitesByLanguage();
    return mangaSitesByLanguage()
      .map((group) => ({ ...group, sites: group.sites.filter(matches) }))
      .filter((group) => group.sites.length > 0);
  }, [query, onlyPorted]);

  const portedCount = useMemo(() => MANGA_SITES.filter(isMangaSitePorted).length, []);

  return (
    <section className={`manga-roster${open ? ' is-open' : ''}`}>
      <button
        type="button"
        className="manga-roster-toggle"
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
      >
        <ChevronDown size={15} aria-hidden />
        <strong>VyseTV site roster</strong>
        <small>{MANGA_SITES.length} sites · {portedCount} readable here</small>
      </button>

      {open ? (
        <div className="manga-roster-body">
          <div className="manga-roster-tools">
            <label className="manga-roster-search">
              <Search size={14} aria-hidden />
              <input
                type="search"
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                placeholder="Filter by name or host"
                aria-label="Filter manga sites"
              />
            </label>
            <label className="manga-roster-only">
              <input
                type="checkbox"
                checked={onlyPorted}
                onChange={(event) => setOnlyPorted(event.target.checked)}
              />
              Readable here only
            </label>
          </div>

          {groups.map((group) => (
            <div key={group.lang} className="manga-roster-group">
              <h4>{group.lang.toUpperCase()} <small>{group.sites.length}</small></h4>
              <ul>
                {group.sites.map((site) => {
                  const ported = isMangaSitePorted(site);
                  return (
                    <li key={site.id} className={ported ? 'is-ported' : ''}>
                      <strong>{site.name}</strong>
                      <small>{site.base.replace(/^https?:\/\//, '')}</small>
                      <span className="manga-roster-engine">
                        {ported ? site.engine : `${site.engine} · not ported`}
                      </span>
                    </li>
                  );
                })}
              </ul>
            </div>
          ))}

          {!groups.length ? <p className="manga-roster-empty">No site matches that filter.</p> : null}
        </div>
      ) : null}
    </section>
  );
}
