import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Clapperboard, LoaderCircle, Play, Plus, RefreshCw } from 'lucide-react';
import type { InstalledAddon, MediaItem } from '../types';
import {
  fetchShorts, hasShortsExample, shortsCatalogs, SHORTS_ADDON_NAME, SHORTS_ADDON_URL,
  type ShortsCatalog,
} from '../services/shortsService';
import { fetchStremioManifest } from '../services/stremioService';
import { Artwork } from './MediaCard';
import './shorts-view.css';

interface ShortsViewProps {
  addons: InstalledAddon[];
  onInstallAddon?: (addon: InstalledAddon) => void;
  onPlay: (item: MediaItem) => void;
  onOpenDetails?: (item: MediaItem) => void;
}

interface Row extends ShortsCatalog {
  items: MediaItem[];
}

/**
 * Shorts: the short films hiding in the addons that are already installed.
 *
 * There is no shorts source of its own — a short is a catalog, marked only by
 * what it is called (`services/shortsService.ts`). When none of the installed
 * addons has one, the tab offers VyseTV's own example addon by name and by
 * link instead of installing it quietly.
 */
export default function ShortsView({ addons, onInstallAddon, onPlay, onOpenDetails }: ShortsViewProps) {
  const [rows, setRows] = useState<Row[]>([]);
  const [failed, setFailed] = useState(false);
  const [loading, setLoading] = useState(true);
  const [installing, setInstalling] = useState(false);
  const [error, setError] = useState('');
  const [reloadKey, setReloadKey] = useState(0);
  const requestRef = useRef(0);

  const shorts = useMemo(() => shortsCatalogs(addons), [addons]);
  const offersExample = useMemo(() => !hasShortsExample(addons), [addons]);

  const load = useCallback(async () => {
    const tag = ++requestRef.current;
    setLoading(true);
    setError('');
    setFailed(false);
    if (!shorts.length) {
      setRows([]);
      setLoading(false);
      return;
    }
    try {
      const next = await fetchShorts(shorts);
      if (tag !== requestRef.current) return;
      setRows(next);
      setFailed(next.length === 0);
    } catch {
      if (tag === requestRef.current) setFailed(true);
    } finally {
      if (tag === requestRef.current) setLoading(false);
    }
  }, [shorts]);

  useEffect(() => {
    void load();
  }, [load, reloadKey]);

  const installExample = async () => {
    setInstalling(true);
    setError('');
    try {
      const addon = await fetchStremioManifest(SHORTS_ADDON_URL);
      onInstallAddon?.(addon);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'The example addon did not answer.');
    } finally {
      setInstalling(false);
    }
  };

  return (
    <section className="shorts-view">
      <header className="shorts-head">
        <div>
          <h2><Clapperboard size={18} aria-hidden /> Shorts</h2>
          <p>Short films from the addons you already have installed{shorts.length ? ` — ${shorts.length} catalog${shorts.length === 1 ? '' : 's'}` : ''}.</p>
        </div>
        <button
          type="button"
          className="shorts-refresh"
          onClick={() => setReloadKey((key) => key + 1)}
          disabled={loading || !shorts.length}
        >
          <RefreshCw size={15} aria-hidden /> Refresh
        </button>
      </header>

      {loading ? (
        <p className="shorts-status"><LoaderCircle size={16} className="spin" aria-hidden /> Loading the catalogs…</p>
      ) : null}

      {error ? <p className="shorts-status is-error">{error}</p> : null}

      {!loading && rows.map((row) => (
        <section key={`${row.addon.manifestUrl}:${row.catalog.id}`} className="shorts-row">
          <h3>
            {row.title}
            <small>{row.addon.manifest.name}</small>
          </h3>
          <div className="shorts-strip">
            {row.items.map((item) => (
              <article key={`${row.catalog.id}:${item.id}`} className="shorts-card">
                <button
                  type="button"
                  className="shorts-poster"
                  onClick={() => onPlay(item)}
                  aria-label={`Play ${item.title}`}
                >
                  <Artwork src={item.poster} fallback={item.backdrop} alt={item.title} />
                  <span className="shorts-play"><Play size={18} aria-hidden /></span>
                </button>
                <button
                  type="button"
                  className="shorts-title"
                  onClick={() => (onOpenDetails ?? onPlay)(item)}
                  title={item.title}
                >
                  {item.title}
                </button>
                {item.year ? <small className="shorts-year">{item.year}</small> : null}
              </article>
            ))}
          </div>
        </section>
      ))}

      {!loading && !rows.length ? (
        <div className="shorts-empty">
          <Clapperboard size={26} aria-hidden />
          <p>
            {shorts.length
              ? 'Those catalogs came back empty.'
              : 'No catalog of yours is called shorts. Install an addon that has one.'}
          </p>
          {failed ? <p className="shorts-hint">A session restart usually fixes a catalog that answered nothing.</p> : null}
          {offersExample ? (
            <button type="button" className="shorts-install" onClick={installExample} disabled={installing}>
              {installing
                ? <LoaderCircle size={15} className="spin" aria-hidden />
                : <Plus size={15} aria-hidden />}
              Install {SHORTS_ADDON_NAME}
            </button>
          ) : null}
          {offersExample ? (
            <a className="shorts-link" href={SHORTS_ADDON_URL} target="_blank" rel="noreferrer">
              Or paste the manifest link in Addons &amp; Plugins
            </a>
          ) : null}
        </div>
      ) : null}
    </section>
  );
}
